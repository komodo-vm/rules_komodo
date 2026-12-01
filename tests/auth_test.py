#!/usr/bin/env python3
"""Exercise Bazel HTTPS authentication against an ephemeral local endpoint.

All credentials and TLS keys are synthetic and exist only in temporary files.
Requires Bazel/Bazelisk, OpenSSL, and a JDK's keytool on PATH.
"""

import base64
import hashlib
import http.server
import json
import os
from pathlib import Path
import shutil
import ssl
import subprocess
import sys
import tempfile
import threading
import unittest


ROOT = Path(__file__).resolve().parents[1]


class _DownloadHandler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        expected, contents = self.server.artifacts[self.path]
        self.server.requests[self.path] = self.server.requests.get(self.path, 0) + 1
        if any(self.headers.get(header) != value for header, value in expected.items()):
            self.send_response(401)
            self.send_header("WWW-Authenticate", 'Basic realm="fixture"')
            self.end_headers()
            return
        self.send_response(200)
        self.send_header("Content-Length", str(len(contents)))
        self.end_headers()
        self.wfile.write(contents)

    def log_message(self, format, *args):
        # Never log request headers or authorization material.
        pass


class AuthenticationTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.bazel = shutil.which(os.environ.get("BAZEL", "bazelisk"))
        openssl = shutil.which("openssl")
        keytool = shutil.which("keytool")
        if not all([cls.bazel, openssl, keytool]):
            raise RuntimeError("Authentication tests require bazelisk (or BAZEL), openssl, and keytool")
        cls.scratch = tempfile.TemporaryDirectory(prefix="rules-komodo-auth-")
        cls.addClassCleanup(cls.scratch.cleanup)
        cls.directory = Path(cls.scratch.name)
        cls.workspace = cls.directory / "consumer"
        cls.workspace.mkdir()
        (cls.workspace / ".bazelversion").write_bytes((ROOT / ".bazelversion").read_bytes())
        (cls.workspace / "BUILD.bazel").write_text("")
        cls.netrc = cls.directory / "credentials.netrc"
        cls.environment = dict(os.environ, NETRC=str(cls.netrc))

        certificate = cls.directory / "certificate.pem"
        key = cls.directory / "key.pem"
        subprocess.run(
            [openssl, "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1",
             "-keyout", str(key), "-out", str(certificate), "-subj", "/CN=localhost",
             "-addext", "subjectAltName=DNS:localhost,IP:127.0.0.1"],
            check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        )
        key.chmod(0o600)
        # Retain the public roots needed for Bazel's own module dependencies.
        cacerts = Path(keytool).resolve().parent.parent / "lib/security/cacerts"
        if not cacerts.exists():
            raise RuntimeError("Cannot locate the JDK trust store beside keytool")
        truststore = cls.directory / "truststore"
        shutil.copyfile(cacerts, truststore)
        subprocess.run(
            [keytool, "-importcert", "-noprompt", "-alias", "rules-komodo-local-fixture",
             "-file", str(certificate), "-keystore", str(truststore), "-storepass", "changeit"],
            check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        )

        cls.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), _DownloadHandler)
        cls.server.artifacts = {}
        cls.server.requests = {}
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(certificate, key)
        cls.server.socket = context.wrap_socket(cls.server.socket, server_side=True)
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()
        cls.addClassCleanup(cls.server.server_close)
        cls.addClassCleanup(cls.server.shutdown)

        cache = Path(os.environ.get("RULES_KOMODO_TEST_CACHE", "/build/caches/bazel/rules_komodo"))
        if not Path("/build/caches").is_dir() and "RULES_KOMODO_TEST_CACHE" not in os.environ:
            cache = cls.directory / "cache"
        cache.mkdir(parents=True, exist_ok=True)
        cls.output = tempfile.TemporaryDirectory(prefix="auth-", dir=cache)
        cls.addClassCleanup(cls.output.cleanup)
        cls.startup = [
            cls.bazel, "--ignore_all_rc_files",
            f"--output_user_root={cls.output.name}/user",
            f"--output_base={cls.output.name}/output",
            f"--host_jvm_args=-Djavax.net.ssl.trustStore={truststore}",
            "--host_jvm_args=-Djavax.net.ssl.trustStorePassword=changeit",
        ]
        cls.repository_cache = cache / "repository"
        cls.addClassCleanup(cls.shutdown_bazel)

    @classmethod
    def shutdown_bazel(cls):
        subprocess.run(
            cls.startup + ["shutdown"], cwd=cls.workspace, env=cls.environment,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60, check=False,
        )

    def fetch(self, name, password, *, bearer=False, authorized=True, helper=None):
        path = f"/{name}/komodo"
        contents = f"#!/bin/sh\n# synthetic artifact {name}\nexit 0\n".encode()
        expected = (
            f"Bearer {password}" if bearer else
            "Basic " + base64.b64encode(f"fixture-user:{password}".encode()).decode()
        )
        headers = {"X-Fixture-License": password} if helper else {"Authorization": expected}
        self.server.artifacts[path] = headers, contents
        attrs = {
            "name": name,
            "version": "0.0.0-test",
            "platform": "linux_x86_64",
            "urls": [f"https://127.0.0.1:{self.server.server_port}{path}"],
            "sha256": hashlib.sha256(contents).hexdigest(),
            "archive_type": "binary",
        }
        if bearer:
            attrs["auth_patterns"] = {"127.0.0.1": "Bearer <password>"}
        arguments = ",\n".join(f"    {key} = {json.dumps(value)}" for key, value in attrs.items())
        (self.workspace / "MODULE.bazel").write_text(
            'module(name = "auth_consumer")\n'
            'bazel_dep(name = "rules_komodo", version = "0.1.0")\n'
            f'local_path_override(module_name = "rules_komodo", path = {json.dumps(str(ROOT))})\n'
            'komodo = use_extension("@rules_komodo//komodo:extensions.bzl", "komodo")\n'
            f"komodo.toolchain(\n{arguments},\n)\n"
            f'use_repo(komodo, "{name}_artifact")\n'
        )
        result = subprocess.run(
            self.startup + ["build", f"@{name}_artifact//:files", "--color=no", "--curses=no",
                            "--noshow_progress", f"--repository_cache={self.repository_cache}"]
            + ([f"--credential_helper=127.0.0.1={helper}"] if helper else []),
            cwd=self.workspace, env=self.environment, stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT, text=True, timeout=240, check=False,
        )
        self.assertNotIn(password, result.stdout, "authorization material appeared in diagnostics")
        self.assertNotIn(self.current_password, result.stdout, "authorization material appeared in diagnostics")
        if authorized:
            self.assertEqual(result.returncode, 0, result.stdout)
            lock = (self.workspace / "MODULE.bazel.lock").read_text()
            self.assertNotIn(password, lock)
            self.assertNotIn(str(self.netrc), lock)
            for build in (Path(self.output.name) / "output/external").glob("*/BUILD.bazel"):
                self.assertNotIn(password, build.read_text())
        else:
            self.assertNotEqual(result.returncode, 0, result.stdout)
            self.assertIn("401", result.stdout)
        self.assertGreater(self.server.requests.get(path, 0), 0, "download unexpectedly skipped HTTPS")

    def write_credentials(self, password):
        self.current_password = password
        self.netrc.write_text(f"machine 127.0.0.1 login fixture-user password {password}\n")
        self.netrc.chmod(0o600)

    def test_basic_credentials_and_external_file_rotation(self):
        first = "synthetic-basic-first"
        second = "synthetic-basic-second"
        self.write_credentials(first)
        self.fetch("basic_first", first)
        # A distinct uncached repository forces a new read of the same netrc path.
        self.write_credentials(second)
        self.fetch("basic_rotated", second)

    def test_bearer_license_template(self):
        password = "synthetic-license-fixture"
        self.write_credentials(password)
        self.fetch("bearer", password, bearer=True)

    def test_incorrect_credentials_are_rejected(self):
        self.write_credentials("synthetic-incorrect")
        self.fetch("unauthorized", "synthetic-required", authorized=False)

    def test_credential_helper_supplies_custom_license_header(self):
        password = "synthetic-helper-license"
        license_file = self.directory / "license.txt"
        license_file.write_text(password)
        license_file.chmod(0o600)
        helper = self.directory / "credential-helper"
        helper.write_text(
            f"#!{sys.executable}\n"
            "import json, pathlib, sys\n"
            "json.load(sys.stdin)\n"
            f"license_value = pathlib.Path({str(license_file)!r}).read_text()\n"
            'print(json.dumps({"headers": {"X-Fixture-License": [license_value]}}))\n'
        )
        helper.chmod(0o700)
        self.write_credentials("synthetic-unused-netrc")
        self.fetch("helper", password, helper=helper)


if __name__ == "__main__":
    unittest.main(verbosity=2)
