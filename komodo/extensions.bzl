"""Root-controlled, lazy acquisition of pinned Komodo toolchains through Bzlmod."""

load(":repositories.bzl", "DISTRIBUTION_ATTRS", "komodo_repository", "komodo_toolchain_repository", "validate_distribution")

_ARCHIVE_PLATFORMS = {
    "linux_x86_64": "linux-amd64",
    "linux_aarch64": "linux-arm64",
    "macos_x86_64": "macos-amd64",
    "macos_aarch64": "macos-arm64",
}

_DEFAULT_VERSION = "0.3.0"
_RELEASE_HASHES = {
    "0.3.0": {"linux_x86_64": "ea117c7a83e862cac37550c390e6135cd0802db1de475768fc10b4e65ec44895"},
    "0.2.1": {"linux_x86_64": "7b696bd1baaec3d8749941ca93a3b6f93a51e3eeb91bbc5f1359515defde0c2d"},
}

def _release_toolchains(release):
    hashes = release.sha256 or _RELEASE_HASHES.get(release.version)
    if not hashes:
        fail("release.sha256 must pin at least one platform")
    if any([platform not in hashes for platform in release.urls]):
        fail("every release URL override must have a matching SHA-256 pin")
    result = []
    for platform, digest in hashes.items():
        if platform not in _ARCHIVE_PLATFORMS:
            fail("unsupported release platform: " + platform)
        result.append(struct(
            name = release.name + "_" + platform,
            platform = platform,
            version = release.version,
            sha256 = digest,
            urls = [release.urls.get(platform, "https://api.elide.cloud/v1/bundles/files/komodo/{}/{}".format(release.version, platform))],
            archive_type = "tar.gz",
            strip_prefix = release.strip_prefix.format(version = release.version, platform = platform, archive_platform = _ARCHIVE_PLATFORMS[platform]),
            executable = release.executable,
            compiler = release.compiler,
            auth_patterns = release.auth_patterns,
        ))
    return result

def _komodo_impl(ctx):
    names = {}
    for mod in ctx.modules:
        # The consuming root selects distribution versions and access endpoints.
        # Dependencies cannot silently override that policy or trigger downloads.
        if not mod.is_root:
            continue
        toolchains = list(mod.tags.toolchain)
        for release in mod.tags.release:
            toolchains.extend(_release_toolchains(release))
        for toolchain in toolchains:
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
        "release": tag_class(
            attrs = {
                "name": attr.string(default = "komodo", doc = "Prefix for <name>_<platform> repositories."),
                "version": attr.string(default = _DEFAULT_VERSION, doc = "Pinned release version."),
                "sha256": attr.string_dict(doc = "Optional replacement platform pins. Unknown releases require explicit pins."),
                "urls": attr.string_dict(doc = "Optional platform to URL overrides, including file:/// archives."),
                "strip_prefix": attr.string(default = "komodo-{version}-{archive_platform}", doc = "Archive root template; may be empty."),
                "executable": attr.string(default = "komodo"),
                "compiler": attr.string(default = "komodoc"),
                "auth_patterns": attr.string_dict(doc = "Authorization templates, never credentials."),
            },
            doc = "Declares a release with pinned per-platform hashes and optional URL overrides.",
        ),
        "toolchain": tag_class(
            attrs = dict(DISTRIBUTION_ATTRS, **{
                "name": attr.string(mandatory = True, doc = "Repository name to import with use_repo and register as @name//:toolchain."),
            }),
            doc = "Pins one execution-platform distribution; only the root module's tags are used.",
        ),
    },
    doc = "Declares platform-specific toolchains without fetching unselected distributions.",
)
