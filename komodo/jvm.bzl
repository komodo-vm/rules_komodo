"""JVM library, binary, test and import rules with standard Kotlin semantics."""

load("//kotlin:jvm.bzl", "kt_jvm_binary", "kt_jvm_import", "kt_jvm_library", "kt_jvm_test")
load(":compile.bzl", "komodo_jvm_compile")

komodo_jvm_binary = kt_jvm_binary
komodo_jvm_test = kt_jvm_test
komodo_jvm_import = kt_jvm_import

def komodo_jvm_library(name, **kwargs):
    """Defines a Kotlin/JVM library; legacy explicit stdlib calls remain supported.

    Args:
        name: Target name.
        **kwargs: Standard kt_jvm_library attributes. Explicit stdlib selects the
            legacy komodo_jvm_compile API, which also requires java_runtime.
    """
    if "stdlib" in kwargs:
        komodo_jvm_compile(name = name, **kwargs)
    else:
        kt_jvm_library(name = name, **kwargs)
