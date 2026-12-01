#!/usr/bin/env python3
"""Exercise downloads and actions from a separate Bzlmod consumer.

Only synthetic fixtures are used. No Komodo distribution or credentials are
needed. Set BAZEL to a Bazel/Bazelisk executable to override `bazelisk`.
"""

import hashlib
import io
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import tarfile
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
INPUT_NAME = "input with spaces and 'quote'.txt"
FAKE_BINARY = b'''#!/bin/sh
set -eu
output=
input=
extra_output=
while [ "$#" -gt 0 ]; do
    case "$1" in
        --output) output="$2"; shift 2 ;;
        --input) input="$2"; shift 2 ;;
        --extra-output) extra_output="$2"; shift 2 ;;
        --literal)
            [ "$2" = 'literal with spaces; $(never-executed) *' ]
            shift 2 ;;
        --data) [ -f "$2" ]; shift 2 ;;
        --sidecar)
            [ -f "${0%/*}/../share/notice.txt" ]
            shift ;;
        --check-env)
            [ "${KOMODO_TEST_ENV:-}" = 'value with spaces' ]
            [ "${KOMODO_TEST_PARENT_SECRET:-}" = '' ]
            [ "${NETRC:-}" = '' ]
            shift ;;
        *) printf 'unexpected fixture argument: %s\\n' "$1" >&2; exit 2 ;;
    esac
done
[ -n "$output" ]
[ -n "$input" ]
while IFS= read -r line || [ -n "$line" ]; do
    printf '%s\\n' "$line"
done < "$input" > "$output"
if [ -n "$extra_output" ]; then printf 'extra output\\n' > "$extra_output"; fi
'''


class IntegrationTest(unittest.TestCase):
    """Run real Bazel repository rules, toolchain resolution, and actions."""

    @classmethod
    def setUpClass(cls):
        executable = os.environ.get("BAZEL", "bazelisk")
        cls.bazel = shutil.which(executable)
        if cls.bazel is None:
            raise RuntimeError(f"Bazel executable not found: {executable}")
        os_name = {"Linux": "linux", "Darwin": "macos"}.get(platform.system())
        cpu = {
            "x86_64": "x86_64",
            "amd64": "x86_64",
            "arm64": "aarch64",
            "aarch64": "aarch64",
        }.get(platform.machine().lower())
        if os_name is None or cpu is None:
            raise unittest.SkipTest("Synthetic shell fixtures need Linux or macOS on x86_64/ARM64")
        cls.host_platform = f"{os_name}_{cpu}"
        cls.scratch = tempfile.TemporaryDirectory(prefix="rules-komodo-tests-")
        cls.directory = Path(cls.scratch.name)
        cls.workspace = cls.directory / "consumer"
        cls.workspace.mkdir()
        cache_root = Path(os.environ.get("RULES_KOMODO_TEST_CACHE", "/build/caches/bazel/rules_komodo"))
        if not Path("/build/caches").is_dir() and "RULES_KOMODO_TEST_CACHE" not in os.environ:
            cache_root = cls.directory / "cache"
        cache_root.mkdir(parents=True, exist_ok=True)
        cls.outputs = tempfile.TemporaryDirectory(prefix="integration-", dir=cache_root)
        cls.repository_cache = cache_root / "repository"
        cls.startup = [
            cls.bazel,
            "--ignore_all_rc_files",
            f"--output_user_root={cls.outputs.name}/user",
            f"--output_base={cls.outputs.name}/output",
        ]
        cls.environment = dict(os.environ)
        cls.environment["KOMODO_TEST_PARENT_SECRET"] = "synthetic-parent-secret"
        cls.netrc = cls.directory / "credentials.netrc"
        cls.netrc.write_text(
            "machine download.example.invalid login synthetic-user password synthetic-netrc-secret\n"
        )
        cls.netrc.chmod(0o600)
        cls.environment["NETRC"] = str(cls.netrc)
        pin = ROOT / ".bazelversion"
        if pin.is_file():
            (cls.workspace / ".bazelversion").write_bytes(pin.read_bytes())
        cls.raw = cls.directory / "komodo"
        cls.raw.write_bytes(FAKE_BINARY)
        cls.raw.chmod(0o755)
        cls.sha256 = hashlib.sha256(FAKE_BINARY).hexdigest()
        cls.archive = cls.directory / "komodo.tar.gz"
        with tarfile.open(cls.archive, "w:gz") as archive:
            for name, contents, mode in [
                ("fixture/bin/komodo", FAKE_BINARY, 0o755),
                ("fixture/share/notice.txt", b"synthetic sidecar\n", 0o644),
                ("fixture/share/BUILD.bazel", b'fail("archive package boundary")\n', 0o644),
            ]:
                member = tarfile.TarInfo(name)
                member.size = len(contents)
                member.mode = mode
                member.mtime = 0
                archive.addfile(member, io.BytesIO(contents))
        cls.archive_sha256 = hashlib.sha256(cls.archive.read_bytes()).hexdigest()

    @classmethod
    def tearDownClass(cls):
        try:
            subprocess.run(
                cls.startup + ["shutdown"],
                cwd=cls.workspace,
                env=cls.environment,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                timeout=60,
                check=False,
            )
        finally:
            cls.outputs.cleanup()
            cls.scratch.cleanup()

    def setUp(self):
        self.write_module()
        (self.workspace / INPUT_NAME).write_text("fixture output\n")
        (self.workspace / "data.txt").write_text("declared data\n")
        self.write_action()

    def write_module(self, **overrides):
        attributes = {
            "name": "test_komodo",
            "version": "0.0.0-test",
            "platform": self.host_platform,
            "urls": [self.raw.as_uri()],
            "sha256": self.sha256,
            "archive_type": "binary",
        }
        attributes.update(overrides)
        tag_arguments = ",\n".join(
            f"    {key} = {json.dumps(value)}" for key, value in attributes.items()
        )
        (self.workspace / "MODULE.bazel").write_text(
            'module(name = "integration_consumer")\n'
            'bazel_dep(name = "rules_komodo", version = "0.1.0")\n'
            f'local_path_override(module_name = "rules_komodo", path = {json.dumps(str(ROOT))})\n'
            'komodo = use_extension("@rules_komodo//komodo:extensions.bzl", "komodo")\n'
            f"komodo.toolchain(\n{tag_arguments},\n)\n"
            'use_repo(komodo, "test_komodo")\n'
            'register_toolchains("@test_komodo//:toolchain")\n'
        )

    def write_action(self, extra_args=(), extra_build=""):
        arguments = [
            "--input",
            f"$(location :{INPUT_NAME})",
            "--output",
            "$@",
            "--literal",
            "literal with spaces; $(never-executed) *",
            "--data",
            "$(location :data.txt)",
            "--check-env",
            *extra_args,
        ]
        (self.workspace / "BUILD.bazel").write_text(
            'load("@rules_komodo//komodo:defs.bzl", "komodo_action")\n'
            'komodo_action(\n'
            '    name = "copy",\n'
            f"    srcs = [{json.dumps(INPUT_NAME)}],\n"
            '    data = ["data.txt"],\n'
            '    outs = ["copied output.txt"],\n'
            f"    args = {json.dumps(arguments)},\n"
            '    env = {"KOMODO_TEST_ENV": "value with spaces"},\n'
            ')\n'
            + extra_build
        )

    def bazel_command(self, command, *arguments, success=True):
        result = subprocess.run(
            self.startup
            + [
                command,
                "--color=no",
                "--curses=no",
                "--noshow_progress",
                f"--repository_cache={self.repository_cache}",
            ]
            + list(arguments),
            cwd=self.workspace,
            env=self.environment,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            timeout=240,
            check=False,
        )
        if success:
            self.assertEqual(result.returncode, 0, result.stdout)
        else:
            self.assertNotEqual(result.returncode, 0, result.stdout)
        return result.stdout

    def test_raw_binary_action_isolated_environment_and_literal_arguments(self):
        self.bazel_command("build", "//:copy")
        self.assertEqual(
            (self.workspace / "bazel-bin/copied output.txt").read_text(), "fixture output\n"
        )
        action = self.bazel_command("aquery", "//:copy", "--output=text")
        self.assertNotIn("synthetic-parent-secret", action)
        self.assertNotIn("synthetic-netrc-secret", action)
        self.assertNotIn(str(self.netrc), action)
        lockfile = (self.workspace / "MODULE.bazel.lock").read_text()
        self.assertNotIn("synthetic-netrc-secret", lockfile)
        self.assertNotIn(str(self.netrc), lockfile)

    def test_archive_sidecar_is_present_in_action_sandbox(self):
        self.write_module(
            urls=[self.archive.as_uri()],
            sha256=self.archive_sha256,
            archive_type="tar.gz",
            strip_prefix="fixture",
            executable="bin/komodo",
            compiler="bin/komodo",
        )
        self.write_action(extra_args=["--sidecar"])
        self.bazel_command("build", "//:copy", "--spawn_strategy=sandboxed")
        self.assertEqual(
            (self.workspace / "bazel-bin/copied output.txt").read_text(), "fixture output\n"
        )

    def test_archive_requires_configured_executable_and_compiler(self):
        for executable, compiler, message in [
            ("bin/missing", "", "distribution does not contain the configured executable file"),
            ("bin/komodo", "bin/missing", "distribution does not contain the configured compiler file"),
        ]:
            with self.subTest(executable=executable, compiler=compiler):
                self.write_module(
                    urls=[self.archive.as_uri()],
                    sha256=self.archive_sha256,
                    archive_type="tar.gz",
                    strip_prefix="fixture",
                    executable=executable,
                    compiler=compiler,
                )
                output = self.bazel_command("build", "//:copy", success=False)
                self.assertIn(message, output)

    def archive_with_symlink(self, filename, target):
        archive_path = self.directory / filename
        with tarfile.open(self.archive, "r:gz") as original:
            with tarfile.open(archive_path, "w:gz") as modified:
                for member in original.getmembers():
                    modified.addfile(member, original.extractfile(member))
                link = tarfile.TarInfo("fixture/bin/komodo-link")
                link.type = tarfile.SYMTYPE
                link.linkname = target
                link.mode = 0o777
                modified.addfile(link)
        return archive_path, hashlib.sha256(archive_path.read_bytes()).hexdigest()

    def test_archive_rejects_symlink_outside_distribution(self):
        outside = self.directory / "outside-distribution.txt"
        outside.write_text("synthetic external data\n")
        # Bazel rewrites absolute archive symlinks underneath the extraction
        # root. A relative link exercises the repository's own escape check.
        target = "../" * 64 + str(outside).lstrip("/")
        archive_path, checksum = self.archive_with_symlink("external-link.tar.gz", target)
        self.write_module(
            urls=[archive_path.as_uri()],
            sha256=checksum,
            archive_type="tar.gz",
            strip_prefix="fixture",
            executable="bin/komodo",
        )
        output = self.bazel_command("build", "//:copy", success=False)
        self.assertIn("distribution symlinks must remain inside the distribution", output)

    def test_archive_allows_internal_file_symlink(self):
        archive_path, checksum = self.archive_with_symlink("internal-link.tar.gz", "komodo")
        self.write_module(
            urls=[archive_path.as_uri()],
            sha256=checksum,
            archive_type="tar.gz",
            strip_prefix="fixture",
            executable="bin/komodo-link",
            compiler="bin/komodo",
        )
        self.write_action(extra_args=["--sidecar"])
        self.bazel_command("build", "//:copy", "--spawn_strategy=sandboxed")
        self.assertEqual(
            (self.workspace / "bazel-bin/copied output.txt").read_text(), "fixture output\n"
        )

    def test_archive_rejects_dangling_symlink(self):
        archive_path, checksum = self.archive_with_symlink("dangling-link.tar.gz", "missing")
        self.write_module(
            urls=[archive_path.as_uri()],
            sha256=checksum,
            archive_type="tar.gz",
            strip_prefix="fixture",
            executable="bin/komodo",
        )
        output = self.bazel_command("build", "//:copy", success=False)
        self.assertIn("distribution contains a dangling symlink", output)

    def test_release_tag_with_local_archive_override(self):
        module = self.workspace / "MODULE.bazel"
        prefix = module.read_text().split("komodo.toolchain(")[0]
        name = "sample_" + self.host_platform
        module.write_text(prefix + "komodo.release(\n" +
            '    name = "sample", version = "0.0.0-test",\n' +
            f"    sha256 = {json.dumps({self.host_platform: self.archive_sha256})},\n" +
            f"    urls = {json.dumps({self.host_platform: self.archive.as_uri()})},\n" +
            '    strip_prefix = "fixture", executable = "bin/komodo", compiler = "bin/komodo",\n)\n' +
            f'use_repo(komodo, "{name}")\nregister_toolchains("@{name}//:toolchain")\n')
        self.write_action(extra_args=["--sidecar"])
        self.bazel_command("build", "//:copy", "--spawn_strategy=sandboxed")
        self.assertEqual((self.workspace / "bazel-bin/copied output.txt").read_text(), "fixture output\n")

    def test_checksum_mismatch_fails(self):
        self.write_module(sha256="0" * 64)
        output = self.bazel_command("build", "//:copy", success=False)
        self.assertIn("checksum", output.lower())

    def test_unselected_platform_does_not_download(self):
        other = "macos_x86_64" if self.host_platform.startswith("linux_") else "linux_x86_64"
        module = self.workspace / "MODULE.bazel"
        with module.open("a") as stream:
            stream.write(
                'komodo.toolchain(\n'
                '    name = "unavailable",\n'
                '    version = "0.0.0-test",\n'
                f"    platform = {json.dumps(other)},\n"
                '    urls = ["https://download.example.invalid/unavailable"],\n'
                f'    sha256 = "{"0" * 64}",\n'
                '    archive_type = "binary",\n'
                ')\n'
                'use_repo(komodo, "unavailable")\n'
                'register_toolchains("@unavailable//:toolchain")\n'
            )
        self.bazel_command("build", "//:copy")

    def test_toolchain_follows_execution_platform(self):
        # This target platform is deliberately different from the host. The
        # Komodo action still runs on the execution platform selected by Bazel.
        other_os = "osx" if self.host_platform.startswith("linux_") else "linux"
        module = self.workspace / "MODULE.bazel"
        with module.open("a") as stream:
            stream.write('bazel_dep(name = "platforms", version = "1.1.0")\n')
        self.write_action(
            extra_build=(
                'platform(\n'
                '    name = "other_target",\n'
                f'    constraint_values = ["@platforms//os:{other_os}", "@platforms//cpu:x86_64"],\n'
                ')\n'
            )
        )
        self.bazel_command("build", "//:copy", "--platforms=//:other_target")

    def test_insecure_or_credential_bearing_urls_are_rejected(self):
        for url, message in [
            ("http://download.example.invalid/komodo", "download URLs must use HTTPS"),
            (
                "https://synthetic-user:synthetic-password@download.example.invalid/komodo",
                "must not contain user information",
            ),
            (
                "https://download.example.invalid/komodo?license=synthetic-license",
                "must not contain query strings or fragments",
            ),
            (
                "https://download.example.invalid/komodo#synthetic-license",
                "must not contain query strings or fragments",
            ),
        ]:
            with self.subTest(url=url):
                self.write_module(urls=[url])
                output = self.bazel_command("build", "//:copy", success=False)
                self.assertIn(message, output)
                self.assertNotIn("Unknown host", output)
                self.assertNotIn("synthetic-password", output)
                self.assertNotIn("synthetic-license", output)

    def test_invalid_metadata_is_rejected(self):
        for invalid, message in [
            ({"sha256": ""}, "sha256 must contain exactly 64 hexadecimal characters"),
            ({"sha256": "not-a-checksum"}, "sha256 must contain exactly 64 hexadecimal characters"),
            ({"platform": "unsupported_platform"}, "unsupported platform"),
            ({"executable": "../outside"}, "executable must be a normalized relative path"),
            ({"executable": "/absolute/komodo"}, "executable must be a normalized relative path"),
        ]:
            with self.subTest(attributes=invalid):
                self.write_module(**invalid)
                output = self.bazel_command("build", "//:copy", success=False)
                self.assertIn(message, output)

    def test_multiple_outputs_reject_ambiguous_dollar_at(self):
        build = (self.workspace / "BUILD.bazel").read_text()
        (self.workspace / "BUILD.bazel").write_text(
            build.replace('outs = ["copied output.txt"]', 'outs = ["first.txt", "second.txt"]')
        )
        output = self.bazel_command("build", "//:copy", success=False)
        self.assertIn("$@", output)

    def test_multiple_outputs_support_explicit_location(self):
        self.write_action(extra_args=["--extra-output", "$(location :second.txt)"])
        build = (self.workspace / "BUILD.bazel").read_text()
        (self.workspace / "BUILD.bazel").write_text(
            build.replace('outs = ["copied output.txt"]', 'outs = ["first.txt", "second.txt"]')
            .replace('"$@"', '"$(location :first.txt)"')
        )
        self.bazel_command("build", "//:copy")
        self.assertEqual((self.workspace / "bazel-bin/first.txt").read_text(), "fixture output\n")
        self.assertEqual((self.workspace / "bazel-bin/second.txt").read_text(), "extra output\n")


if __name__ == "__main__":
    unittest.main(verbosity=2)
