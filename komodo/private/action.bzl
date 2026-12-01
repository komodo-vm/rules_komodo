"""Declared-output Komodo actions."""

_TOOLCHAIN = "//komodo:toolchain_type"

def _location_paths(value):
    # expand_location returns shell-escaped paths. Decode only its result, never
    # the caller's argv: actions.run must receive literal paths without quotes.
    result = ""
    quote = ""
    escaped = False
    for char in value.elems():
        if escaped:
            result += char
            escaped = False
        elif char == "\\" and quote != "'":
            escaped = True
        elif char in ["'", '"'] and (not quote or char == quote):
            quote = "" if quote else char
        else:
            result += char
    if quote or escaped:
        fail("could not decode Bazel location expansion")
    return result

def _expand(ctx, value):
    if "$@" in value:
        if len(ctx.outputs.outs) != 1:
            fail("$@ requires exactly one output; use $(location <output>) for multiple outputs")
        value = value.replace("$@", ctx.outputs.outs[0].path)
    parts = value.split("$(")
    expanded = parts[0]
    for part in parts[1:]:
        if part.startswith("location ") or part.startswith("locations "):
            if ")" not in part:
                fail("unterminated location expansion")
            expression, suffix = part.split(")", 1)
            paths = ctx.expand_location("$(" + expression + ")", targets = ctx.attr.srcs + ctx.attr.data)
            expanded += _location_paths(paths) + suffix
        else:
            expanded += "$(" + part
    return expanded

def _komodo_action_impl(ctx):
    toolchain = ctx.toolchains[_TOOLCHAIN]
    args = ctx.actions.args()
    args.add_all([_expand(ctx, arg) for arg in ctx.attr.args])
    ctx.actions.run(
        executable = toolchain.executable,
        arguments = [args],
        inputs = depset(ctx.files.srcs + ctx.files.data),
        tools = toolchain.files,
        outputs = ctx.outputs.outs,
        env = {key: _expand(ctx, value) for key, value in ctx.attr.env.items()},
        use_default_shell_env = False,
        mnemonic = "KomodoAction",
        progress_message = "Running Komodo for %{label}",
        toolchain = _TOOLCHAIN,
    )
    return [DefaultInfo(files = depset(ctx.outputs.outs))]

komodo_action = rule(
    implementation = _komodo_action_impl,
    attrs = {
        "args": attr.string_list(
            mandatory = True,
            doc = "One argv element per item. Supports $(location), $(locations), and single-output $@; no shell expansion.",
        ),
        "data": attr.label_list(allow_files = True, doc = "Additional declared action inputs."),
        "env": attr.string_dict(doc = "Explicit non-secret action environment; supports location expansion."),
        "outs": attr.output_list(mandatory = True, allow_empty = False, doc = "Files that this invocation must create."),
        "srcs": attr.label_list(allow_files = True, doc = "Source inputs available to location expansion."),
    },
    toolchains = [_TOOLCHAIN],
    doc = "Runs a pinned Komodo toolchain with declared inputs and outputs, without a shell.",
)
