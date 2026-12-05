# Kotlin API sample

This consumer uses both `@rules_komodo//kotlin:jvm.bzl` and unchanged upstream
`@rules_kotlin//kotlin:jvm.bzl` targets with the same compiler adapter.

1. Configure the [Cloud credential helper](../../docs/authentication.md) for the default Linux x86-64 release, or set a local archive URL on `komodo.release`.
2. Set `JAVA_HOME` to a compatible JDK (tested with JDK 25).
3. Run `bazel run //:run` and `bazel test //:test` from this directory.

The example explicitly enables the stock compatibility builder and retains
upstream defaults, including dependency reports. Native compilation requires
matching compiler capabilities and configuration as described in
[Kotlin compatibility](../../docs/kotlin-compatibility.md). Executed compilation
actions report which builder is used. Expected program output: `Hello, world!`.
