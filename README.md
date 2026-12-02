# rules_komodo

Bazel rules for pinned Komodo binary distributions. Requires Bazel 8 or 9 and
Bzlmod. Distribution URLs, checksums, and access credentials are supplied
separately. This repository contains neither Komodo binaries nor credentials.

The API provides:

- Checksummed downloads, lazy execution-platform toolchain selection, and complete
  distribution inputs for sandboxed or remote actions.
- Kotlin-compatible library, binary, JVM test, import, option and plugin APIs.
  A Komodo compiler adapter also works with unchanged `rules_kotlin` BUILD files.
  See [Kotlin compatibility](docs/kotlin-compatibility.md) for explicit fallback
  policy and native capabilities.
- `komodo_action` for custom commands with declared inputs and outputs.
- `komodo_jvm_library` for JVM libraries that compose with `rules_elide` and
  `rules_graalvm` through standard Java providers.
- Source formatting, checking, and lint aspects, plus `komodo_test` with native
  execution and JUnit reports. See [source tools and tests](docs/quality-tools.md).

## Install

The [hello sample](examples/hello/README.md) is a runnable consumer with release
metadata supplied separately. Its `komodo.release` declaration takes a version,
per-platform SHA-256 pins, and optional URL overrides for local archives or
alternate endpoints. The lower-level setup below supports custom packaging.

Until this ruleset has a published release, use a local checkout:

```sh
git clone https://github.com/komodo-vm/rules_komodo.git
```

```starlark
bazel_dep(name = "rules_komodo", version = "0.1.0")
local_path_override(module_name = "rules_komodo", path = "../rules_komodo")

komodo = use_extension("@rules_komodo//komodo:extensions.bzl", "komodo")
komodo.toolchain(
    name = "komodo_linux",
    version = "REPLACE_WITH_DISTRIBUTION_VERSION",
    platform = "linux_x86_64",
    urls = ["https://downloads.example.invalid/komodo.tar.gz"],
    sha256 = "REPLACE_WITH_64_HEX_DIGEST",
    strip_prefix = "REPLACE_WITH_ARCHIVE_PREFIX",
    executable = "komodo",
    compiler = "komodoc",  # Optional; needed by komodo_jvm_library.
)
use_repo(komodo, "komodo_linux")
register_toolchains("@komodo_linux//:toolchain")
```

Replace the illustrative metadata with values provided for your distribution.
No default version or checksum is built in. Configure one lower-level tag per
execution platform and register each toolchain. The extension understands
`linux_x86_64`, `linux_aarch64`, `macos_x86_64`, and `macos_aarch64`; this is not a
promise that distributions exist for every platform. Toolchain selection follows
the execution platform, including remote workers, rather than the client OS or
target platform. OS and CPU constraints do not describe libc compatibility;
choose workers compatible with the supplied binary.

For a raw executable, set `archive_type = "binary"` and omit `strip_prefix`.
Archives retain their relative file layout. Only selected distributions are
downloaded; platform registration itself does not fetch binaries. Only the root
module's extension tags are used, so applications control versions and endpoints.

## Authentication

Use a host-scoped Bazel credential helper or a netrc file stored outside the
checkout. Basic username/password authentication works with netrc by default.
For a license accepted as a bearer token, configure only the template:

```starlark
auth_patterns = {"downloads.example.invalid": "Bearer <password>"},
```

The license value belongs in the external netrc password field. Custom headers
or short-lived tokens can be supplied by a credential helper. See
[authentication](docs/authentication.md) for setup and CI guidance.

## Build rules

For ordinary JVM targets, use `komodo_jvm_library`, `komodo_jvm_binary`,
`komodo_jvm_test`, and `komodo_jvm_import` from `komodo:defs.bzl`, or the compatible
`kt_jvm_*` names from `kotlin:jvm.bzl`. See the
[Kotlin sample](examples/kotlin/README.md) for toolchain registration and usage.
The lower-level action rule is available for custom commands:

```starlark
load("@rules_komodo//komodo:defs.bzl", "komodo_action")

komodo_action(
    name = "result",
    srcs = ["generate.ktir"],
    outs = ["result.txt"],
    args = ["$(location generate.ktir)", "--", "$@"],
)
```

`komodo_action` passes each argument as one argv element without a shell. Declare
all additional inputs in `data`; use `env` only for non-secret settings. Commands
requiring a JDK should use `komodo_jvm_library` or a custom rule that declares the
JDK as an input. The example above illustrates argument wiring for a program
that accepts an output path; the distribution determines runtime requirements.

See the [API reference](docs/api.md) and [Java integrations](docs/integrations.md)
for the typed JVM rule and composition examples.

See [remote builds and caches](docs/remote-builds.md) for RBE, remote build
caching, and CI credential provisioning.

## Development

```sh
python3 tests/integration_test.py
python3 tests/auth_test.py
python3 tests/credential_helper_test.py
python3 tests/quality_test.py
```

Tests use synthetic distributions and temporary consumers; no private download
access is needed. `BAZEL` selects the Bazel or Bazelisk executable. Set
`USE_BAZEL_VERSION` to test another supported version with Bazelisk. Authentication
tests also require OpenSSL and the JDK's `keytool`.

Run `tools/check.sh` for formatting, integration, and authentication checks.
On this host, reusable caches go under `/build/caches/bazel/rules_komodo`;
`RULES_KOMODO_TEST_CACHE` overrides that location. Scratch fixtures are removed
after tests. See [CONTRIBUTING.md](CONTRIBUTING.md) for scope and release checks.

Licensed under Apache-2.0. This license covers the rules, not downloaded software.
