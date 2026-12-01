"""Pinned Komodo distributions and execution-platform toolchain registration.

Authentication stays in Bazel's credential helper or an external netrc file.
Only authorization *templates*, never credential values, belong in attributes.
"""

load("@bazel_tools//tools/build_defs/repo:utils.bzl", "get_auth")

_PLATFORMS = {
    "linux_aarch64": [Label("@platforms//os:linux"), Label("@platforms//cpu:aarch64")],
    "linux_x86_64": [Label("@platforms//os:linux"), Label("@platforms//cpu:x86_64")],
    "macos_aarch64": [Label("@platforms//os:macos"), Label("@platforms//cpu:aarch64")],
    "macos_x86_64": [Label("@platforms//os:macos"), Label("@platforms//cpu:x86_64")],
}

_TOOLCHAIN_BZL = Label("//komodo:toolchain.bzl")
_TOOLCHAIN_TYPE = Label("//komodo:toolchain_type")

def _validate_relative_path(value, attribute, allow_empty = False):
    if not value and allow_empty:
        return
    if not value or any([part in ["", ".", ".."] for part in value.split("/")]):
        fail("%s must be a normalized relative path without '.' or '..' components" % attribute)
    if any([character in value for character in ["\\", ":", "*", "?", "[", "]", "\n", "\r"]]):
        fail("%s must be a literal relative path without label or glob syntax" % attribute)

def _validate_urls(urls):
    if not urls:
        fail("urls must contain at least one HTTPS or file URL")
    for url in urls:
        # Never echo a rejected URL: it may contain accidentally supplied secrets.
        if "?" in url or "#" in url:
            fail("download URLs must not contain query strings or fragments; use external credentials")
        if url.startswith("https://"):
            authority = url[len("https://"):].split("/")[0]
            if not authority or "@" in authority or "%" in authority:
                fail("HTTPS download URLs require a host and must not contain user information")
        elif url.startswith("file:///"):
            pass
        else:
            fail("download URLs must use HTTPS (or absolute file URLs for local fixtures)")
        if any([character in url for character in ["\n", "\r", "\t", " "]]):
            fail("download URLs must not contain whitespace")

def validate_distribution(attrs):
    """Validate public distribution metadata before any download.

    Args:
        attrs: Repository attributes or a module extension toolchain tag.
    """
    if attrs.platform not in _PLATFORMS:
        fail("unsupported platform; choose one of: %s" % ", ".join(sorted(_PLATFORMS)))
    if not attrs.version.strip():
        fail("version must be nonempty")
    if len(attrs.sha256) != 64 or any([character not in "0123456789abcdefABCDEF" for character in attrs.sha256.elems()]):
        fail("sha256 must contain exactly 64 hexadecimal characters")
    _validate_urls(attrs.urls)
    _validate_relative_path(attrs.executable, "executable")
    _validate_relative_path(attrs.compiler, "compiler", allow_empty = True)
    _validate_relative_path(attrs.strip_prefix, "strip_prefix", allow_empty = True)
    if attrs.archive_type == "binary" and attrs.strip_prefix:
        fail("strip_prefix cannot be used with archive_type = 'binary'")
    if attrs.archive_type == "binary" and attrs.compiler and attrs.compiler != attrs.executable:
        fail("a raw binary distribution cannot provide a separate compiler")
    for host, pattern in attrs.auth_patterns.items():
        if not host or any([character in host for character in ["/", "@", " ", "\r", "\n"]]):
            fail("auth_patterns keys must be host names")
        if "<password>" not in pattern:
            fail("auth_patterns values must use <password>; supply credentials outside the repository")
        if "\n" in pattern or "\r" in pattern:
            fail("auth_patterns values must not contain newlines")

def _registration(toolchain, platform):
    return """
toolchain(
    name = "toolchain",
    toolchain = {toolchain},
    toolchain_type = {toolchain_type},
    exec_compatible_with = {constraints},
)
""".format(
        toolchain = repr(toolchain),
        toolchain_type = repr(str(_TOOLCHAIN_TYPE)),
        constraints = repr([str(constraint) for constraint in _PLATFORMS[platform]]),
    )

def _remove_package_boundaries(ctx):
    # Distribution archives are data, not Bazel packages. Remove their package
    # markers so glob includes every runtime sidecar in the generated package.
    root = ctx.path("distribution").realpath
    root_prefix = str(root) + "/"
    pending = [root]
    for _ in range(256):
        following = []
        for directory in pending:
            for child in directory.readdir():
                if not child.exists:
                    fail("distribution contains a dangling symlink")
                if not str(child.realpath).startswith(root_prefix):
                    fail("distribution symlinks must remain inside the distribution")
                if child.basename in ["BUILD", "BUILD.bazel"]:
                    if child.is_dir:
                        fail("distribution contains a directory named BUILD or BUILD.bazel")
                    ctx.delete(child)
                elif child.is_dir:
                    # Do not follow directory symlinks: archives must carry their
                    # runtime directories directly, rather than depend on a host.
                    if child.realpath != child:
                        fail("distribution directory symlinks are not supported")
                    following.append(child)
        if not following:
            return
        pending = following
    fail("distribution exceeds the supported directory nesting depth")

def _komodo_repository_impl(ctx):
    validate_distribution(ctx.attr)
    distribution = "distribution/" + ctx.attr.executable
    download_args = dict(
        url = ctx.attr.urls,
        sha256 = ctx.attr.sha256.lower(),
        canonical_id = " ".join(ctx.attr.urls),
        auth = get_auth(ctx, ctx.attr.urls),
    )
    if ctx.attr.archive_type == "binary":
        ctx.download(output = distribution, executable = True, **download_args)
    else:
        ctx.download_and_extract(
            output = "distribution",
            type = ctx.attr.archive_type,
            stripPrefix = ctx.attr.strip_prefix,
            **download_args
        )
    _remove_package_boundaries(ctx)
    binary = ctx.path(distribution)
    if not binary.exists or binary.is_dir:
        fail("distribution does not contain the configured executable file")
    compiler_attr = ""
    if ctx.attr.compiler:
        compiler = "distribution/" + ctx.attr.compiler
        compiler_path = ctx.path(compiler)
        if not compiler_path.exists or compiler_path.is_dir:
            fail("distribution does not contain the configured compiler file")
        compiler_attr = "    compiler = %s,\n" % repr(compiler)
    ctx.file("BUILD.bazel", """
load({toolchain_bzl}, "komodo_toolchain")

package(default_visibility = ["//visibility:public"])

exports_files(glob(["distribution/**"]))

alias(name = "komodo", actual = {executable})

filegroup(
    name = "files",
    srcs = glob(["distribution/**"], exclude = ["**/BUILD", "**/BUILD.bazel"]),
)

komodo_toolchain(
    name = "toolchain_impl",
    executable = {executable},
    files = [":files"],
    version = {version},
{compiler_attr})
""".format(
        toolchain_bzl = repr(str(_TOOLCHAIN_BZL)),
        executable = repr(distribution),
        version = repr(ctx.attr.version),
        compiler_attr = compiler_attr,
    ) + _registration(":toolchain_impl", ctx.attr.platform))

DISTRIBUTION_ATTRS = {
    "archive_type": attr.string(
        doc = "Bazel archive format; empty infers it from URLs, 'binary' downloads a single executable.",
    ),
    "auth_patterns": attr.string_dict(
        doc = "Host-to-Authorization templates, e.g. {'downloads.example.invalid': 'Bearer <password>'}. No secrets.",
    ),
    "compiler": attr.string(
        doc = "Optional compiler executable path relative to the extracted distribution.",
    ),
    "executable": attr.string(
        default = "komodo",
        doc = "Executable path relative to the extracted distribution or raw download destination.",
    ),
    "platform": attr.string(
        mandatory = True,
        doc = "Execution platform: linux_x86_64, linux_aarch64, macos_x86_64, or macos_aarch64.",
    ),
    "sha256": attr.string(mandatory = True, doc = "Required SHA-256 of the distribution bytes."),
    "strip_prefix": attr.string(doc = "Optional archive directory prefix to remove."),
    "urls": attr.string_list(mandatory = True, doc = "HTTPS mirrors of identical bytes, without embedded credentials or query strings."),
    "version": attr.string(mandatory = True, doc = "Explicit distribution version for toolchain metadata."),
}

komodo_repository = repository_rule(
    implementation = _komodo_repository_impl,
    attrs = dict(DISTRIBUTION_ATTRS, **{
        "netrc": attr.string(doc = "Optional external netrc path; normally use NETRC or the user's netrc."),
    }),
    environ = ["NETRC", "HOME", "USERPROFILE"],
    doc = "Downloads a checksum-pinned distribution. Credentials are read only during repository fetching.",
)

def _toolchain_repository_impl(ctx):
    ctx.file("BUILD.bazel", "package(default_visibility = [\"//visibility:public\"])\n" + _registration(
        "@%s//:toolchain_impl" % ctx.attr.artifact_repo,
        ctx.attr.platform,
    ))

komodo_toolchain_repository = repository_rule(
    implementation = _toolchain_repository_impl,
    attrs = {
        "artifact_repo": attr.string(mandatory = True),
        "platform": attr.string(mandatory = True),
    },
    doc = "Creates lightweight registration metadata without fetching the distribution.",
)
