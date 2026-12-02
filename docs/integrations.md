# Java integrations

The preferred high-level API follows `rules_kotlin`: library, binary, JVM test,
and import rules use its standard attributes and providers. See
[Kotlin compatibility](kotlin-compatibility.md) for setup. The explicit
JDK/stdlib compilation API described below remains supported as
`komodo_jvm_compile` and through legacy `komodo_jvm_library` calls with `stdlib`.

`komodo_jvm_library` uses standard `JavaInfo` and `JavaRuntimeInfo` contracts.
There is no required dependency on either `rules_elide` or `rules_graalvm`, and
no duplicate installation of their toolchains. Add and configure those rulesets
in the consuming application's module as needed.

## Compile with an explicit JDK

Configure a Komodo distribution with `compiler = "komodoc"`, then import its
artifact repository alongside the registration repository:

```starlark
use_repo(komodo, "komodo_linux", "komodo_linux_artifact")
```

In a BUILD file:

```starlark
load("@rules_java//java:defs.bzl", "java_import")
load("@rules_komodo//komodo:jvm.bzl", "komodo_jvm_library")

java_import(
    name = "komodo_stdlib",
    jars = ["@komodo_linux_artifact//:distribution/lib/kotlin-stdlib.jar"],
)

komodo_jvm_library(
    name = "app",
    srcs = ["App.kt"],
    java_runtime = "@graalvm//:jdk",
    stdlib = ":komodo_stdlib",
    deps = [":support"],  # For example, an elide_java_library target.
    jvm_target = "21",
)
```

Here `@graalvm` is the name you assigned a distribution from `rules_graalvm`;
its `:jdk` supplies `JavaRuntimeInfo`. Any hermetically declared Java runtime
provider also works. Use the stdlib matching the pinned Komodo distribution.
For multiple execution platforms, arrange the stdlib import for the selected
distribution (or use a separately pinned identical jar).

`deps` can contain `elide_java_library` or `elide_kotlin_library` outputs. The
compile action sees their transitive compile jars; its output propagates their
runtime jars and the stdlib to downstream consumers. Compatibility of individual
libraries remains a property of the selected compiler and dependencies.

## Native-image consumers

Choose the native-image integration already used by your application:

```starlark
load("@rules_graalvm//graalvm:defs.bzl", "native_image")

native_image(
    name = "app_native",
    deps = [":app"],
    main_class = "example.AppKt",
)
```

Or:

```starlark
load("@rules_elide//elide:defs.bzl", "elide_native_image")

elide_native_image(
    name = "app_native",
    deps = [":app"],
    main_class = "example.AppKt",
)
```

Configure each consumer's native-image toolchain through its own ruleset. These
examples describe provider composition; they do not install GraalVM or Elide.
The tests verify action construction and Java provider propagation with fixtures.
Real compilation and native-image compatibility require access to the selected
Komodo distribution and are separate release checks.
