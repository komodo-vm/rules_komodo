# Source tools and native tests

These rules require a distribution that implements the requested commands.
They never substitute another compiler or ignore unsupported options.

## Aspects

```sh
bazel build //path:target \
  --aspects=@rules_komodo//komodo:aspects.bzl%komodo_fmt_aspect \
  --output_groups=komodo_fmt
bazel build //path:target \
  --aspects=@rules_komodo//komodo:aspects.bzl%komodo_check_aspect \
  --output_groups=komodo_check
bazel build //path:target \
  --aspects=@rules_komodo//komodo:aspects.bzl%komodo_lint_aspect \
  --output_groups=komodo_lint
```

The aspects traverse `deps`, `exports`, and Kotlin `associates` and schedule one invocation per source
owner. They use `KomodoSourceInfo` from this ruleset, or adapt ordinary `srcs`
labels containing Kotlin files, including compatible rules_elide targets.
They do not infer sources from output jars. Targets without Kotlin sources
propagate dependency reports without creating their own action.

Each output group contains JSON reports with source paths, command exit status,
stdout, and stderr. Findings fail the build and are also printed in action logs;
Bazel may not retain declared report outputs from failed actions. Sources are
copied into temporary storage before running tools, accommodating sandbox
symlinks and protecting original files. Formatting invokes `fmt --check`, so it
never edits workspace sources. Formatting and linting explicitly select the
frontend required by those commands.

Use an explicit adapter for per-module settings or nonstandard rules:

```starlark
load("@rules_komodo//komodo:defs.bzl", "komodo_sources")

komodo_sources(
    name = "quality",
    srcs = ["Example.kt"],
    deps = [":dependency_sources"],
    format_style = "google",
    lint_rules = [],  # Empty selects the compiler's default rules.
    include_generated = False,
)
```

`format_style` accepts `google`, `meta`, `kotlinlang`, or `elide`. Formatting and
linting skip generated files by default and only process files owned by the
target's repository. Checking includes the declared source dependency closure,
including generated files. An optional `java_runtime` supplies a declared JDK;
otherwise the selected Bazel Java runtime is used. JVM library targets provide
their explicitly configured JDK to the aspects automatically.

The current `check` CLI has no classpath option. The check aspect fails explicitly
for binary dependencies instead of pretending to validate them. Use normal
compilation for classpath-aware validation; formatting and linting can still run.

## Native tests

```starlark
load("@rules_komodo//komodo:defs.bzl", "komodo_test")

komodo_test(
    name = "unit_tests",
    size = "small",
    srcs = ["ExampleTest.kt"],
    data = ["fixture.txt"],
)
```

Run with `bazel test //path:unit_tests`. Sources may be Kotlin files or exactly
one compiled test archive. `deps` accepts JavaInfo for runtime classpath jars.
`java_runtime` selects a declared JDK; `frontend` optionally selects `k2` or
`substrate`; `power_assert` defaults to true. Test data is available through the
Bazel runfiles workspace. The rule includes the full distribution and JDK.

The wrapper handles directory and manifest runfiles and directs the runtime's
JUnit report to `XML_OUTPUT_FILE`. Bazel receives the runtime exit status. Standard Bazel test result
caching applies. Credentials are not declared test inputs.

The current runtime does not support individual-test filtering or sharding.
`--test_filter`, extra `--test_arg` values, and `shard_count > 1` fail explicitly.
Use separate test targets until the runtime supplies those interfaces.

Run `bazel coverage --instrument_test_targets --combined_report=lcov //path:unit_tests` for merged line
coverage. On a normal test run, set `coverage = True` or `profile = True` on
`komodo_test` to retain `coverage.lcov` or the CPU trace `profile.json` in the
target’s undeclared test outputs. With `--nozip_undeclared_test_outputs` these
files are under `bazel-testlogs/path/unit_tests/test.outputs/`.

## Documentation

Load `komodo_doc` from `@rules_komodo//komodo:defs.bzl` and declare an output.
The extension selects HTML, Markdown, plain text, or a documentation JAR.

```starlark
komodo_doc(name = "api", srcs = ["Example.kt"], out = "api.md")
```

Run `bazel build //path:api`. The optional `java_runtime` selects a declared JDK.
