"""Root-controlled, lazy acquisition of pinned Komodo toolchains through Bzlmod."""

load(":repositories.bzl", "DISTRIBUTION_ATTRS", "komodo_repository", "komodo_toolchain_repository", "validate_distribution")

def _komodo_impl(ctx):
    names = {}
    for mod in ctx.modules:
        # The consuming root selects distribution versions and access endpoints.
        # Dependencies cannot silently override that policy or trigger downloads.
        if not mod.is_root:
            continue
        for toolchain in mod.tags.toolchain:
            validate_distribution(toolchain)
            if not toolchain.name:
                fail("toolchain name must be nonempty")
            for name in [toolchain.name, toolchain.name + "_artifact"]:
                if name in names:
                    fail("duplicate or colliding Komodo repository name: %s" % name)
                names[name] = True
            komodo_repository(
                name = toolchain.name + "_artifact",
                **{attribute: getattr(toolchain, attribute) for attribute in DISTRIBUTION_ATTRS}
            )
            komodo_toolchain_repository(
                name = toolchain.name,
                artifact_repo = toolchain.name + "_artifact",
                platform = toolchain.platform,
            )

    # Consumers may also import *_artifact to reference bundled libraries.
    # Do not prescribe an exhaustive use_repo list for those optional imports.
    return ctx.extension_metadata(reproducible = True)

komodo = module_extension(
    implementation = _komodo_impl,
    tag_classes = {
        "toolchain": tag_class(
            attrs = dict(DISTRIBUTION_ATTRS, **{
                "name": attr.string(mandatory = True, doc = "Repository name to import with use_repo and register as @name//:toolchain."),
            }),
            doc = "Pins one execution-platform distribution; only the root module's tags are used.",
        ),
    },
    doc = "Declares platform-specific toolchains without fetching unselected distributions.",
)
