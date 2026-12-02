"""Compatible public API backed by rules_kotlin; register a Komodo Kotlin toolchain."""

load("@rules_kotlin//kotlin:core.bzl", _BtapiRuntimeInfo = "BtapiRuntimeInfo", _kt_btapi_runtime = "kt_btapi_runtime", _kt_compiler_plugin = "kt_compiler_plugin", _kt_javac_options = "kt_javac_options", _kt_kotlinc_options = "kt_kotlinc_options", _kt_ksp_plugin = "kt_ksp_plugin", _kt_plugin_cfg = "kt_plugin_cfg")
load("//kotlin:toolchain.bzl", _define_komodo_kt_toolchain = "define_komodo_kt_toolchain")

kt_compiler_plugin = _kt_compiler_plugin
kt_ksp_plugin = _kt_ksp_plugin
kt_plugin_cfg = _kt_plugin_cfg
kt_kotlinc_options = _kt_kotlinc_options
kt_javac_options = _kt_javac_options
kt_btapi_runtime = _kt_btapi_runtime
BtapiRuntimeInfo = _BtapiRuntimeInfo

define_kt_toolchain = _define_komodo_kt_toolchain
