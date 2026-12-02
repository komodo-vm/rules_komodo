# Kotlin API sample

This consumer uses both `@rules_komodo//kotlin:jvm.bzl` and unchanged upstream
`@rules_kotlin//kotlin:jvm.bzl` targets with the same compiler adapter.

1. Copy `release.MODULE.bazel.example` to `release.local.MODULE.bazel` and fill
   in your supplied version, hash and optional URL override.
2. Configure download authentication outside the checkout if needed.
3. Set `JAVA_HOME` to the JDK required by your distribution.
4. Run `bazel run //:run` and `bazel test //:test` from this directory.

The example explicitly enables the stock compatibility builder and retains
upstream defaults, including dependency reports. Native compilation requires
matching compiler capabilities and configuration as described in
[Kotlin compatibility](../../docs/kotlin-compatibility.md). Executed compilation
actions report which builder is used. Expected program output: `Hello, world!`.

Release metadata and machine-local settings are ignored. No credentials or
private release pins are committed.
