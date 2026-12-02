"""Komodo builder substitution for the rules_kotlin 2.4.21 toolchain contract."""

load("@rules_java//java/common:java_common.bzl", "java_common")
load("@rules_kotlin//kotlin:core.bzl", "define_kt_toolchain")

_KOMODO = "//komodo:toolchain_type"
_KOTLIN = Label("@rules_kotlin//kotlin/internal:kt_toolchain_type")

def _key(ctx, file):
    return file.short_path[3:] if file.short_path.startswith("../") else ctx.workspace_name + "/" + file.short_path

def _quote(value):
    return "'" + value.replace("'", "'\"'\"'") + "'"

def _builder_impl(ctx):
    tc = ctx.toolchains[_KOMODO]
    if not tc.compiler:
        fail("the Komodo distribution must provide a compiler")
    jdk = ctx.attr.java_runtime[java_common.JavaRuntimeInfo]
    java = [f for f in jdk.files.to_list() if f.path == jdk.java_executable_exec_path]
    if not java:
        fail("java_runtime must declare bin/java")
    config = ctx.actions.declare_file(ctx.label.name + ".json")
    ctx.actions.write(config, json.encode({
        "compiler": _key(ctx, tc.compiler),
        "java": _key(ctx, java[0]),
        "fallback": _key(ctx, ctx.executable.fallback) if ctx.attr.fallback else None,
        "fallback_files": [_key(ctx, f) for f in ctx.attr.fallback[DefaultInfo].default_runfiles.files.to_list()] if ctx.attr.fallback else [],
        "native_language_version": ctx.attr.native_language_version,
        "native_api_version": ctx.attr.native_api_version,
        "force_fallback": ctx.attr.force_fallback,
    }))
    launcher = ctx.actions.declare_file(ctx.label.name + ".sh")
    ctx.actions.write(launcher, """#!/usr/bin/env bash
set -euo pipefail
f=bazel_tools/tools/bash/runfiles/runfiles.bash
if [[ -d "${RUNFILES_DIR:-$0.runfiles}" ]]; then
  export RUNFILES_DIR="${RUNFILES_DIR:-$0.runfiles}"
  source "$RUNFILES_DIR/$f"
else
  export RUNFILES_MANIFEST_FILE="${RUNFILES_MANIFEST_FILE:-$0.runfiles_manifest}"
  source "$(grep -sm1 "^$f " "$RUNFILES_MANIFEST_FILE" | cut -d' ' -f2-)"
fi
export JAVA_RUNFILES="${RUNFILES_DIR:-}"
exec "$(rlocation %s)" "$(rlocation %s)" "$@"
""" % (_quote(_key(ctx, ctx.executable._driver)), _quote(_key(ctx, config))), is_executable = True)
    runfiles = ctx.runfiles(files = [config], transitive_files = depset(transitive = [tc.files, jdk.files]))
    for target in [ctx.attr._driver, ctx.attr._runfiles] + ([ctx.attr.fallback] if ctx.attr.fallback else []):
        runfiles = runfiles.merge(target[DefaultInfo].default_runfiles)
    return [DefaultInfo(executable = launcher, runfiles = runfiles)]

_builder = rule(
    implementation = _builder_impl,
    executable = True,
    attrs = {
        "java_runtime": attr.label(default = "@rules_java//toolchains:current_java_runtime", cfg = "exec", providers = [java_common.JavaRuntimeInfo]),
        "fallback": attr.label(executable = True, cfg = "exec"),
        "native_language_version": attr.string(),
        "native_api_version": attr.string(),
        "force_fallback": attr.string(),
        "_driver": attr.label(default = "//komodo/private:kotlin_builder", executable = True, cfg = "exec"),
        "_runfiles": attr.label(default = "@rules_shell//shell/runfiles"),
    },
    toolchains = [_KOMODO],
)

def _toolchain_impl(ctx):
    base = ctx.attr.base[platform_common.ToolchainInfo]

    # Retain every upstream field, including providers used by plugins and IDEs.
    fields = {key: getattr(base, key) for key in dir(base) if key not in ["to_json", "to_proto"]}
    if ctx.attr.language_version:
        fields["language_version"] = ctx.attr.language_version
    if ctx.attr.api_version:
        fields["api_version"] = ctx.attr.api_version
    fields["komodo_kotlin"] = True
    fields["kotlinbuilder"] = ctx.attr.builder
    fields["ksp2"] = ctx.attr.ksp2

    # This bridge is one-shot. Never advertise an unimplemented worker protocol
    # or path-mapping support to Bazel, including for the fallback executable.
    fields["execution_requirements"] = {}
    if ctx.attr.jdeps == "disabled":
        if base.experimental_report_unused_deps != "off" or base.experimental_strict_kotlin_deps != "off" or base.experimental_reduce_classpath_mode != "NONE" or base.experimental_prune_transitive_deps:
            fail("jdeps cannot be disabled with strict/unused dependency checks or classpath reduction")
        fields["jvm_emit_jdeps"] = False
    return [platform_common.ToolchainInfo(**fields)]

_toolchain = rule(
    implementation = _toolchain_impl,
    attrs = {
        "base": attr.label(mandatory = True, providers = [platform_common.ToolchainInfo]),
        "builder": attr.label(mandatory = True, executable = True, cfg = "exec"),
        "ksp2": attr.label(mandatory = True, executable = True, cfg = "exec"),
        "jdeps": attr.string(default = "inherit", values = ["inherit", "disabled"]),
        "language_version": attr.string(),
        "api_version": attr.string(),
    },
)

def define_komodo_kt_toolchain(
        name,
        compatibility_fallback = False,
        language_version = None,
        api_version = None,
        native_language_version = "",
        native_api_version = "",
        java_runtime = Label("@rules_java//toolchains:current_java_runtime"),
        jdeps = "inherit",
        exec_compatible_with = [],
        target_compatible_with = [],
        target_settings = [],
        **kwargs):
    """Defines a toolchain for unchanged upstream or rules_komodo Kotlin rules.

    Register the resulting target in MODULE.bazel. Also register the downloaded
    Komodo execution toolchain. The stock builder is used only when explicitly
    enabled and a request requires a feature not exposed by the native CLI.

    Args:
        name: Toolchain target name.
        compatibility_fallback: Allow diagnosed fallback for unsupported actions.
        language_version: Requested language level, validated by the selected compiler.
        api_version: Requested API level, validated by the selected compiler.
        native_language_version: Distributor-declared default language level.
        native_api_version: Distributor-declared default API level.
        java_runtime: JDK declared for both native and fallback builders.
        jdeps: Inherit upstream dependency reporting, or explicitly disable it.
        exec_compatible_with: Execution constraints for toolchain registration.
        target_compatible_with: Target constraints for toolchain registration.
        target_settings: Target settings for toolchain registration.
        **kwargs: Forwarded to upstream define_kt_toolchain.
    """
    define_kt_toolchain(name = name + "_base", **kwargs)
    for suffix, executable, reason in [
        ("builder", Label("@rules_kotlin//src/main/kotlin:build"), ""),
        ("ksp2", Label("@rules_kotlin//src/main/kotlin:ksp2"), "KSP requires the compatibility builder"),
    ]:
        _builder(
            name = name + "_" + suffix,
            fallback = executable if compatibility_fallback else None,
            native_language_version = native_language_version,
            native_api_version = native_api_version,
            java_runtime = java_runtime,
            force_fallback = reason,
        )
    _toolchain(
        name = name + "_impl",
        base = ":" + name + "_base_impl",
        builder = ":" + name + "_builder",
        ksp2 = ":" + name + "_ksp2",
        jdeps = jdeps,
        language_version = language_version,
        api_version = api_version,
    )
    native.toolchain(
        name = name,
        toolchain_type = _KOTLIN,
        toolchain = ":" + name + "_impl",
        exec_compatible_with = exec_compatible_with,
        target_compatible_with = target_compatible_with,
        target_settings = target_settings,
    )
