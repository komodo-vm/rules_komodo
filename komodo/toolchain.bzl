"""Toolchain contract for downloaded or user-provided Komodo distributions."""

KomodoToolchainInfo = provider(
    doc = "A Komodo executable and its complete distribution inputs.",
    fields = {
        "compiler": "File or None: optional compiler entry point.",
        "executable": "File: entry point, in the execution configuration.",
        "files": "depset[File]: executable and all companion distribution files.",
        "version": "str: caller-supplied release identifier.",
    },
)

def _komodo_toolchain_impl(ctx):
    files = depset(
        [ctx.file.executable] + ([ctx.file.compiler] if ctx.file.compiler else []),
        transitive = [target[DefaultInfo].files for target in ctx.attr.files],
    )
    info = KomodoToolchainInfo(
        compiler = ctx.file.compiler,
        executable = ctx.file.executable,
        files = files,
        version = ctx.attr.version,
    )
    return [
        info,
        platform_common.ToolchainInfo(
            komodo = info,
            compiler = info.compiler,
            executable = info.executable,
            files = info.files,
            version = info.version,
        ),
        DefaultInfo(files = files),
    ]

komodo_toolchain = rule(
    implementation = _komodo_toolchain_impl,
    attrs = {
        "compiler": attr.label(
            allow_single_file = True,
            cfg = "exec",
            doc = "Optional compiler entry point from the same distribution.",
        ),
        "executable": attr.label(
            mandatory = True,
            allow_single_file = True,
            cfg = "exec",
            doc = "Entry point in the distribution; must already have executable permissions.",
        ),
        "files": attr.label_list(
            allow_files = True,
            cfg = "exec",
            doc = "All files needed by the executable, preserving their relative layout.",
        ),
        "version": attr.string(doc = "Release identifier for diagnostics and consumers."),
    },
    doc = "Defines an implementation for //komodo:toolchain_type.",
)
