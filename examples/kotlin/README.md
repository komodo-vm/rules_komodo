# Kotlin API sample

This consumer uses both `@rules_komodo//kotlin:jvm.bzl` and unchanged upstream
`@rules_kotlin//kotlin:jvm.bzl` targets with the same compiler adapter.

1. Configure the [Cloud credential helper](../../docs/authentication.md) for Komodo 0.3.0 on Linux x86-64. To use a downloaded release archive, add
   `urls = {"linux_x86_64": "file:///absolute/path/komodo-0.3.0-linux-amd64.tar.gz"}`
   to the existing `komodo.release(...)` in `MODULE.bazel`. Both paths use the built-in checksum.
2. Set `JAVA_HOME` to a compatible JDK (tested with JDK 25).
3. Run `bazel run //:run` and `bazel test //:test` from this directory.

The example explicitly enables the stock compatibility builder and retains
upstream defaults, including dependency reports. Native compilation requires
matching compiler capabilities and configuration as described in
[Kotlin compatibility](../../docs/kotlin-compatibility.md). Executed compilation
actions report which builder is used. Expected program output: `Hello, world!`.
