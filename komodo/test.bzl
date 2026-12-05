"""Bazel-native test targets for the downloaded runtime."""

load("@rules_java//java/common:java_common.bzl", "java_common")
load("@rules_java//java/common:java_info.bzl", "JavaInfo")
load(":providers.bzl", "KomodoSourceInfo")

_TOOLCHAIN = "//komodo:toolchain_type"

def _runfile(ctx, file):
    return file.short_path[3:] if file.short_path.startswith("../") else ctx.workspace_name + "/" + file.short_path

def _quote(value):
    return "'" + value.replace("'", "'\"'\"'") + "'"

def _impl(ctx):
    sources = ctx.files.srcs
    if not sources or any([f.extension not in ["kt", "ktir"] for f in sources]):
        fail("srcs must contain Kotlin files or a single compiled test archive")
    if any([f.extension == "ktir" for f in sources]) and len(sources) != 1:
        fail("a compiled test archive must be the only srcs entry")
    if ctx.attr.shard_count > 1:
        fail("the current runtime has no test-sharding interface; use separate komodo_test targets")
    tc = ctx.toolchains[_TOOLCHAIN]
    jdk = ctx.attr.java_runtime[java_common.JavaRuntimeInfo]
    classpath = depset(transitive = [dep[JavaInfo].transitive_runtime_jars for dep in ctx.attr.deps])
    jdk_files = jdk.files.to_list()
    java = [f for f in jdk_files if f.path == jdk.java_executable_exec_path]
    if not java:
        fail("java_runtime must declare its java executable as a file")
    manifest = ctx.actions.declare_file(ctx.label.name + ".test-inputs.json")
    ctx.actions.write(manifest, json.encode({
        "runtime": _runfile(ctx, tc.executable),
        "java": _runfile(ctx, java[0]),
        "sources": [_runfile(ctx, f) for f in sources],
        "source_paths": [f.path for f in sources],
        "classpath": [_runfile(ctx, f) for f in classpath.to_list()],
        "frontend": ctx.attr.frontend,
        "power_assert": ctx.attr.power_assert,
        "profile": ctx.attr.profile,
        "coverage": ctx.attr.coverage,
    }))
    executable = ctx.actions.declare_file(ctx.label.name + ".sh")
    lib = "bazel_tools/tools/bash/runfiles/runfiles.bash"
    ctx.actions.write(executable, """#!/usr/bin/env bash
set -euo pipefail
if [[ -d "${RUNFILES_DIR:-$0.runfiles}" ]]; then
  export RUNFILES_DIR="${RUNFILES_DIR:-$0.runfiles}"
  source "$RUNFILES_DIR/"%s
elif [[ -f "${RUNFILES_MANIFEST_FILE:-$0.runfiles_manifest}" ]]; then
  export RUNFILES_MANIFEST_FILE="${RUNFILES_MANIFEST_FILE:-$0.runfiles_manifest}"
  source "$(grep -sm1 '^%s ' "$RUNFILES_MANIFEST_FILE" | cut -d' ' -f2-)"
else
  echo 'Cannot locate test runfiles' >&2
  exit 1
fi
exec "$(rlocation %s)" "$(rlocation %s)" "$@"
""" % (_quote(lib), lib, _quote(_runfile(ctx, ctx.executable._driver)), _quote(_runfile(ctx, manifest))), is_executable = True)
    runfiles = ctx.runfiles(
        files = sources + ctx.files.data + [manifest],
        transitive_files = depset(transitive = [tc.files, jdk.files, classpath]),
    )
    for target in [ctx.attr._driver, ctx.attr._runfiles] + ctx.attr.data:
        runfiles = runfiles.merge(target[DefaultInfo].default_runfiles)
    return [
        DefaultInfo(executable = executable, runfiles = runfiles),
        coverage_common.instrumented_files_info(ctx, source_attributes = ["srcs"], extensions = ["kt"]),
        KomodoSourceInfo(
            srcs = depset([f for f in sources if f.extension == "kt"]),
            transitive_srcs = depset([f for f in sources if f.extension == "kt"]),
            java_runtime = jdk,
            format_style = "google",
            lint_rules = [],
            include_generated = False,
            classpath = classpath,
        ),
    ]

komodo_test = rule(
    implementation = _impl,
    test = True,
    attrs = {
        "srcs": attr.label_list(allow_files = [".kt", ".ktir"], mandatory = True),
        "deps": attr.label_list(providers = [JavaInfo], doc = "Runtime classpath dependencies."),
        "data": attr.label_list(allow_files = True, doc = "Test data available in the Bazel runfiles workspace."),
        "java_runtime": attr.label(default = "@rules_java//toolchains:current_java_runtime", providers = [java_common.JavaRuntimeInfo], cfg = "exec"),
        "frontend": attr.string(default = "", values = ["", "k2", "substrate"]),
        "profile": attr.bool(doc = "Write the CPU trace to test outputs."),
        "coverage": attr.bool(doc = "Write an LCOV report to test outputs."),
        "power_assert": attr.bool(default = True),
        "_lcov_merger": attr.label(
            cfg = "exec",
            default = configuration_field(fragment = "coverage", name = "output_generator"),
        ),
        "_driver": attr.label(default = "//komodo/private:test_driver", executable = True, cfg = "exec"),
        "_runfiles": attr.label(default = "@rules_shell//shell/runfiles"),
    },
    toolchains = [_TOOLCHAIN],
    doc = "Runs native tests with declared inputs, process exit status, Bazel timeouts, and JUnit XML.",
)
