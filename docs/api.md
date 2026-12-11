# API

## Kotlin-compatible JVM rules

The primary JVM API provides `komodo_jvm_library`, `komodo_jvm_binary`,
`komodo_jvm_test`, and `komodo_jvm_import` through `komodo:defs.bzl`. The
`kotlin:jvm.bzl` facade exports the upstream `kt_jvm_*` names. Both use standard
Kotlin rule attributes and providers. See [Kotlin compatibility](kotlin-compatibility.md)
for the compiler adapter, registration, fallback policy, and tested scope.

## Downloads

For conventional release archives, use `komodo.release(name, version, sha256,
urls = {})`. `sha256` maps execution platforms to their archive digests; `urls`
optionally overrides individual platforms with HTTPS or absolute file URLs.
Only pinned platforms are declared. Repositories are named `<name>_<platform>`
and `<name>_<platform>_artifact`, with the same lazy toolchain selection as below.
The default endpoint is the Cloud artifact GET API and requires the configured
credential helper. With no arguments, `komodo.release()` selects 0.3.0. The
[Linux x86-64 archive](https://api.elide.cloud/v1/bundles/files/komodo/0.3.0/linux_x86_64)
has SHA-256 `ea117c7a83e862cac37550c390e6135cd0802db1de475768fc10b4e65ec44895`.
An explicit nonempty `sha256` map replaces the built-in platform pins.

Optional `strip_prefix` is a template accepting `{version}`, `{platform}`, and
`{archive_platform}`; its default is `komodo-{version}-{archive_platform}`.
`executable`, `compiler`, and `auth_patterns` can also be overridden. Use the
lower-level `toolchain` tag for raw binaries, mirrors, or other archive formats.

Load extension `komodo` from `@rules_komodo//komodo:extensions.bzl`. Its
`toolchain` tag takes:

| Attribute | Meaning |
| --- | --- |
| `name` | Unique repository name; register `@name//:toolchain`. |
| `version` | Required distribution identifier. |
| `platform` | Required execution OS and CPU pair, as listed in the README. |
| `urls` | Required HTTPS mirror list, all serving identical bytes. |
| `sha256` | Required 64-character hexadecimal checksum. |
| `archive_type` | Empty for inference, a Bazel archive format, or `binary`. |
| `strip_prefix` | Archive prefix to strip; empty by default. |
| `executable` | Relative entry point, default `komodo`. |
| `compiler` | Optional relative compiler entry point, typically `komodoc`. |
| `auth_patterns` | Host-to-Authorization templates containing `<password>`. |

The extension creates `name` for registration and `name_artifact` for distribution
contents. Import the latter with `use_repo` only when you need file labels such
as `@name_artifact//:distribution/lib/kotlin-stdlib.jar`. It exposes `:files`,
`:komodo`, and `:toolchain_impl`. Importing an artifact file intentionally fetches
that artifact even if its toolchain is not selected.

Archive executables must already have executable permissions. The rules remove
archived BUILD files so package boundaries cannot hide companion files. Directory
symlinks, dangling links, and file symlinks outside the distribution are rejected.
Raw binaries are marked executable automatically.

For direct repository use, load `komodo_repository` through `use_repo_rule` from
`@rules_komodo//komodo:repositories.bzl`. It accepts the same distribution
attributes plus `netrc`, and exports `:toolchain` directly. Unlike the extension,
registering this direct repository may fetch it during toolchain discovery.

## komodo_action

Load from `@rules_komodo//komodo:defs.bzl`. `srcs` and `data` are declared inputs;
`outs` is a nonempty output list. `args` is a required list, with one literal argv
element per item. `$(location label)` substitutes a declared input/output path,
`$(locations label)` joins a target's paths with spaces into a single argument,
and `$@` refers to the only output. Use separate arguments for separate input
files. No shell or general Make-variable expansion occurs. `env` is an explicit
string dictionary with the same path expansion. The ambient shell environment
is not inherited.

The rule returns `DefaultInfo` containing its outputs. All distribution files
are action tools. The rule uses the execution toolchain selected for
`@rules_komodo//komodo:toolchain_type`.

## komodo_jvm_compile (explicit JDK and stdlib)

Legacy `komodo_jvm_library` calls with `stdlib` use this implementation.

Load from `@rules_komodo//komodo:defs.bzl`. Kotlin-only `srcs`, an explicit
`java_runtime` carrying `JavaRuntimeInfo`, and a matching `stdlib` carrying
`JavaInfo` are required. `deps` supplies compile and runtime dependencies;
`runtime_deps` supplies runtime-only dependencies. Both accept `JavaInfo`.
`module_name` defaults to the target name and `jvm_target` defaults to `17`.

The toolchain must have a `compiler` entry point. Compilation declares the
compiler distribution, complete JDK, source files, and transitive compile jars.
It sets `JAVA_HOME` from that JDK. The resulting jar exposes `JavaInfo`, including
stdlib and dependency propagation, for downstream Java consumers. Target JVM
support and source compatibility depend on the selected distribution.

## Custom toolchains

`komodo_toolchain`, exported from `defs.bzl`, accepts `executable`, optional
`compiler`, `files`, and `version`. Register it with a native `toolchain` target
and execution-platform constraints. It returns `KomodoToolchainInfo` and
`ToolchainInfo` exposing `executable`, `compiler`, `files`, and `version`.
`ToolchainInfo.komodo` contains the typed provider. Custom rules should include
the complete `files` depset in their action tools.

## Source tools and native tests

Load `komodo_sources`, `KomodoSourceInfo`, and `komodo_test` from
`@rules_komodo//komodo:defs.bzl`. The formatting, checking, and lint aspects are
exported by `@rules_komodo//komodo:aspects.bzl`. See
[source tools and native tests](quality-tools.md) for attributes, output groups,
source traversal, and current CLI limitations.
