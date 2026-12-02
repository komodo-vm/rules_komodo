# Kotlin rule and toolchain compatibility

The supported integration baseline is `rules_kotlin` 2.4.21 with Bazel 8 or 9.
There are two independent entry points:

- Replace `@rules_kotlin//kotlin:jvm.bzl` with
  `@rules_komodo//kotlin:jvm.bzl`, keeping `kt_jvm_library`, `kt_jvm_binary`,
  `kt_jvm_test`, `kt_jvm_import`, and their attributes unchanged.
- Keep the upstream BUILD files unchanged and register the Komodo Kotlin
  toolchain below.

Both use the actual upstream rule implementations and provider identities.
The replacement library/binary/test macros add an empty data dependency that
checks adapter registration; forgetting registration fails instead of silently
selecting the stock toolchain. Imports do not need a compiler.
This preserves `JavaInfo`, `KtJvmInfo`, source jars, resources, exports,
`neverlink`, runtime dependencies, associates, plugins, Java compilation, JVM
launchers, JUnit, and IDE integration. It also preserves upstream validation.
`kotlin:core.bzl` exposes option and plugin rules; its `define_kt_toolchain`
alias creates the Komodo adapter. `kotlin:android.bzl` forwards the Android APIs,
but Android SDK builds are not part of this repository's tested compatibility
matrix. JavaScript and Native platform rules are not supplied by this baseline.
This is BUILD API compatibility, not a replacement for rules_kotlin's repository
extensions or internal packages. The ruleset depends on rules_kotlin itself.

For names matching this ruleset, `komodo:defs.bzl` also exports
`komodo_jvm_library`, `komodo_jvm_binary`, `komodo_jvm_test`, and
`komodo_jvm_import`. `komodo_test` remains the separate native runtime test rule;
`komodo_jvm_test` runs JVM tests through the upstream JUnit runner.

## Register the compiler adapter

First declare and register your downloaded Komodo execution toolchains using
`komodo.release` or `komodo.toolchain`. Then define this target in a BUILD file:

```starlark
load("@rules_komodo//kotlin:toolchain.bzl", "define_komodo_kt_toolchain")

define_komodo_kt_toolchain(
    name = "komodo_kotlin",
    compatibility_fallback = True,
    jvm_target = "17",
    # Optional explicit JavaRuntimeInfo, including a rules_graalvm JDK:
    # java_runtime = "@graalvm//:jdk",
)
```

Register it in the consuming root's MODULE.bazel:

```starlark
register_toolchains("//:komodo_kotlin")
```

This registration wins over rules_kotlin's transitive default registration.
Execution/target constraints and target settings can be specified on the macro.
Ordinary upstream toolchain options are forwarded to `define_kt_toolchain`.
Pin the stock Kotlin distribution through rules_kotlin's own module extension
when a different compatibility compiler is required.

`compatibility_fallback` defaults to **False**. Enabling it authorizes the stock
builder for requests the native CLI cannot express. Every such executed action
prints `rules_komodo: compatibility fallback` and its reason. Cache hits do not
rerun that diagnostic. Native actions print `rules_komodo: native compile`.
Unsupported requests fail with an explanation when fallback is disabled.
A native compilation error is never retried with the stock compiler.

The default upstream configuration requests dependency reports and class-based
lambdas. These currently require fallback. Registration alone therefore provides
compatibility, but does not imply every action runs through Komodo.

## Select native-compatible compilation

The distributor must supply the compiler's default language and API levels.
Set `native_language_version` and `native_api_version` to those values and set
`language_version` and `api_version` to the same levels. Neither native default
is guessed from the release version. Configure matching `jvm_stdlibs` and
`jvm_runtime` JavaInfo targets; these can import jars from the pinned artifact
repository. Keep the fallback distribution compatible with those libraries.

For Kotlin-only JVM compilation without dependency reporting, also set:

```starlark
load("@rules_komodo//kotlin:core.bzl", "kt_kotlinc_options")

kt_kotlinc_options(name = "native_options", x_lambdas = "indy")

# On define_komodo_kt_toolchain:
# kotlinc_options = ":native_options",
# jdeps = "disabled",
```

These are explicit semantic choices: `indy` selects the Kotlin 2.x compiler's
lambda default; `jdeps = "disabled"` turns off dependency report generation.
Disabling reports is rejected with strict/unused dependency checks, classpath
reduction, or dependency pruning. The default `jdeps = "inherit"` preserves the
upstream setting. No fake dependency reports or ABI jars are generated.

Native compilation currently accepts Kotlin source files, the requested module
name and JVM target, and the full declared classpath. Other requests route to
fallback: compiler plugins, KAPT/KSP, friends, mixed Java sources, source archives,
ABI extraction, coverage, dependency reports, differing language/API levels,
non-default compiler options, and unknown builder protocol fields. Compiler
flags are never silently discarded. KSP's separate invocation is also gated by
the fallback setting. Resource packaging, source jars, exports, JavaInfo and
launchers continue to be handled by upstream rules for native compilations.

The adapter uses one-shot actions. It does not advertise persistent workers,
multiplexing or path mapping. Complete distribution, JDK, Python interpreter,
and optional fallback runfiles are declared, including for remote execution.
Credentials remain repository-download concerns and are never action inputs.
Directory and manifest tool runfiles are tested. Final JVM launchers retain
upstream behavior; in particular, manifest-only execution with a local JDK can
fail in the upstream launcher. Local sandbox execution is tested; this adapter
has not yet been exercised on an RBE service.

## Validation and migration

The [Kotlin sample](../examples/kotlin/README.md) mixes the new and original load
paths. Regression tests cover the native protocol, explicit fallback, imports,
resources, exports, mixed Java/Kotlin, associates, manifest runfiles, JUnit XML,
and failure propagation. Local release validation also compiles and runs JVM
binaries and JUnit tests through the real native compiler.

The original explicit-JDK/stdlib rule remains available as
`komodo_jvm_compile`. Existing `komodo_jvm_library` calls with a `stdlib` attribute
continue to use that implementation. New calls without `stdlib` use the standard
Kotlin library API and require the Kotlin toolchain registration above.

To eliminate fallback, the compiler-side contract still needs Kotlin option and
language/API selection, friend paths, source-archive handling, plugin/processor
integration, dependency metadata, ABI output, and coverage support. These are
capability gaps rather than features emulated by the rules.
