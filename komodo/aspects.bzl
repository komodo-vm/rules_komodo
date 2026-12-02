"""Read-only formatting, checking, and lint aspects with separate output groups."""

load("@rules_java//java/common:java_common.bzl", "java_common")
load("@rules_java//java/common:java_info.bzl", "JavaInfo")
load(":providers.bzl", "KomodoSourceInfo")

_TOOLCHAIN = "//komodo:toolchain_type"
_FmtInfo = provider("Transitive quality reports.", fields = {"reports": "Transitive reports."})
_CheckInfo = provider("Transitive quality reports.", fields = {"reports": "Transitive reports."})
_LintInfo = provider("Transitive quality reports.", fields = {"reports": "Transitive reports."})
_CollectedSourcesInfo = provider("Source metadata adapted from ordinary srcs/deps rules.", fields = {"info": "KomodoSourceInfo or None."})

def _collect(target, ctx):
    if KomodoSourceInfo in target:
        return [_CollectedSourcesInfo(info = target[KomodoSourceInfo])]
    if not ctx.rule:
        return [_CollectedSourcesInfo(info = None)]
    raw = getattr(ctx.rule.attr, "srcs", [])
    srcs = [f for dep in raw for f in dep[DefaultInfo].files.to_list() if f.extension == "kt"] if type(raw) == "list" else []
    transitive = []
    jars = []
    for name in ["deps", "exports", "associates"]:
        for dep in getattr(ctx.rule.attr, name, []):
            info = dep[_CollectedSourcesInfo].info if _CollectedSourcesInfo in dep else None
            if info:
                transitive.append(info.transitive_srcs)
                jars.append(info.classpath)
            elif JavaInfo in dep:
                jars.append(dep[JavaInfo].transitive_compile_time_jars)
    info = KomodoSourceInfo(
        srcs = depset(srcs),
        transitive_srcs = depset(srcs, transitive = transitive),
        java_runtime = None,
        format_style = "google",
        lint_rules = [],
        include_generated = False,
        classpath = depset(transitive = jars),
    ) if srcs or transitive or jars else None
    return [_CollectedSourcesInfo(info = info)]

_source_adapter = aspect(implementation = _collect, attr_aspects = ["deps", "exports", "associates"], provides = [_CollectedSourcesInfo])

def _run(target, ctx, mode, info_type):
    transitive = []
    for name in ["deps", "exports", "associates"]:
        for dep in getattr(ctx.rule.attr, name, []) if ctx.rule else []:
            if info_type in dep:
                transitive.append(dep[info_type].reports)
    reports = []
    source_info = target[_CollectedSourcesInfo].info if _CollectedSourcesInfo in target else None
    if source_info:
        srcs = source_info.transitive_srcs.to_list() if mode == "check" else [f for f in source_info.srcs.to_list() if source_info.include_generated or f.is_source]

        # Foreign repository sources need an explicit adapter in that repository.
        if mode != "check":
            srcs = [f for f in srcs if f.owner.repo_name == target.label.repo_name]
        if srcs:
            toolchain = ctx.toolchains[_TOOLCHAIN]
            if not toolchain.compiler:
                fail("quality aspects require a toolchain compiler")
            if mode == "check" and source_info.classpath.to_list():
                fail("komodoc check currently has no classpath option; use compilation to validate targets with binary dependencies")
            jdk = source_info.java_runtime or ctx.attr._java_runtime[java_common.JavaRuntimeInfo]
            report = ctx.actions.declare_file(ctx.label.name + ".komodo-" + mode + ".json")
            config = ctx.actions.declare_file(ctx.label.name + ".komodo-" + mode + ".inputs.json")
            ctx.actions.write(config, json.encode({
                "mode": mode,
                "compiler": toolchain.compiler.path,
                "java_home": jdk.java_home,
                "sources": [f.path for f in srcs],
                "style": source_info.format_style,
                "rules": source_info.lint_rules,
                "report": report.path,
            }))
            ctx.actions.run(
                executable = ctx.attr._driver[DefaultInfo].files_to_run,
                arguments = [config.path],
                inputs = depset(srcs + [config], transitive = [jdk.files]),
                tools = toolchain.files,
                outputs = [report],
                mnemonic = "Komodo" + mode.capitalize(),
                progress_message = "Komodo " + mode + " %{label}",
                toolchain = _TOOLCHAIN,
            )
            reports.append(report)
    all_reports = depset(reports, transitive = transitive)
    return [info_type(reports = all_reports), OutputGroupInfo(**{"komodo_" + mode: all_reports})]

def _fmt(target, ctx):
    return _run(target, ctx, "fmt", _FmtInfo)

def _check(target, ctx):
    return _run(target, ctx, "check", _CheckInfo)

def _lint(target, ctx):
    return _run(target, ctx, "lint", _LintInfo)

_ATTRS = {
    "_driver": attr.label(default = "//komodo/private:quality_driver", executable = True, cfg = "exec"),
    "_java_runtime": attr.label(default = "@rules_java//toolchains:current_java_runtime", cfg = "exec"),
}

komodo_fmt_aspect = aspect(implementation = _fmt, attr_aspects = ["deps", "exports", "associates"], attrs = _ATTRS, toolchains = [_TOOLCHAIN], requires = [_source_adapter])
komodo_check_aspect = aspect(implementation = _check, attr_aspects = ["deps", "exports", "associates"], attrs = _ATTRS, toolchains = [_TOOLCHAIN], requires = [_source_adapter])
komodo_lint_aspect = aspect(implementation = _lint, attr_aspects = ["deps", "exports", "associates"], attrs = _ATTRS, toolchains = [_TOOLCHAIN], requires = [_source_adapter])
