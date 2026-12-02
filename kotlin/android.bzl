"""Compatible public API backed by rules_kotlin; register a Komodo Kotlin toolchain."""

load("@rules_kotlin//kotlin:android.bzl", _kt_android_library = "kt_android_library", _kt_android_local_test = "kt_android_local_test")

kt_android_library = _kt_android_library
kt_android_local_test = _kt_android_local_test
