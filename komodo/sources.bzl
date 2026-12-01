"""Explicit source adapter for quality tooling, including other rulesets."""

load("@rules_java//java/common:java_common.bzl", "java_common")
load("@rules_java//java/common:java_info.bzl", "JavaInfo")
load(":providers.bzl", "KomodoSourceInfo")

def _impl(ctx):
    return [
        DefaultInfo(files = depset(ctx.files.srcs)),
        KomodoSourceInfo(
            srcs = depset(ctx.files.srcs),
            transitive_srcs = depset(ctx.files.srcs, transitive = [dep[KomodoSourceInfo].transitive_srcs for dep in ctx.attr.deps if KomodoSourceInfo in dep]),
            java_runtime = ctx.attr.java_runtime[java_common.JavaRuntimeInfo] if ctx.attr.java_runtime else None,
            format_style = ctx.attr.format_style,
            lint_rules = ctx.attr.lint_rules,
            include_generated = ctx.attr.include_generated,
            classpath = depset(transitive = [dep[KomodoSourceInfo].classpath if KomodoSourceInfo in dep else dep[JavaInfo].transitive_compile_time_jars for dep in ctx.attr.deps if KomodoSourceInfo in dep or JavaInfo in dep]),
        ),
    ]

komodo_sources = rule(
    implementation = _impl,
    attrs = {
        "srcs": attr.label_list(allow_files = [".kt"], mandatory = True),
        "deps": attr.label_list(doc = "Dependency edges traversed by tooling aspects."),
        "java_runtime": attr.label(cfg = "exec", providers = [java_common.JavaRuntimeInfo]),
        "format_style": attr.string(default = "google", values = ["google", "meta", "kotlinlang", "elide"]),
        "lint_rules": attr.string_list(),
        "include_generated": attr.bool(default = False),
    },
    doc = "Adapts a module's source labels and dependencies to quality aspects without compiling it.",
)
