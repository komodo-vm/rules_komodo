"""Kotlin/JVM API with upstream semantics and explicit Komodo registration."""

load("@rules_kotlin//kotlin:jvm.bzl", _kt_javac_options = "kt_javac_options", _kt_jvm_binary = "kt_jvm_binary", _kt_jvm_import = "kt_jvm_import", _kt_jvm_library = "kt_jvm_library", _kt_jvm_test = "kt_jvm_test")

_TYPE = Label("@rules_kotlin//kotlin/internal:kt_toolchain_type")

def _require_impl(ctx):
    if not getattr(ctx.toolchains[_TYPE], "komodo_kotlin", False):
        fail("register define_komodo_kt_toolchain in MODULE.bazel before using rules_komodo JVM rules; the selected Kotlin toolchain is not Komodo-backed")
    return [DefaultInfo()]

_require = rule(implementation = _require_impl, toolchains = [_TYPE])

def _declare(upstream, name, kwargs):
    # An empty data dependency checks registration without changing JavaInfo,
    # classpaths, outputs, source ownership or the upstream implementation.
    guard = name + "__komodo_toolchain"
    _require(
        name = guard,
        tags = ["manual"],
        visibility = ["//visibility:private"],
        target_compatible_with = kwargs.get("target_compatible_with", []),
        exec_compatible_with = kwargs.get("exec_compatible_with", []),
    )
    attrs = dict(kwargs)
    attrs["data"] = (attrs.get("data") or []) + [":" + guard]
    upstream(name = name, **attrs)

def kt_jvm_library(name, **kwargs):
    """Defines an upstream Kotlin library using the registered Komodo adapter.

    Args:
        name: Target name.
        **kwargs: Unchanged upstream kt_jvm_library attributes.
    """
    _declare(_kt_jvm_library, name, kwargs)

def kt_jvm_binary(name, **kwargs):
    """Defines an upstream JVM launcher using the registered Komodo adapter.

    Args:
        name: Target name.
        **kwargs: Unchanged upstream kt_jvm_binary attributes.
    """
    _declare(_kt_jvm_binary, name, kwargs)

def kt_jvm_test(name, **kwargs):
    """Defines an upstream JUnit test using the registered Komodo adapter.

    Args:
        name: Target name.
        **kwargs: Unchanged upstream kt_jvm_test attributes.
    """
    _declare(_kt_jvm_test, name, kwargs)

kt_jvm_import = _kt_jvm_import
kt_javac_options = _kt_javac_options
