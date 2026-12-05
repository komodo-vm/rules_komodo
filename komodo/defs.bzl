"""Public build rules for Komodo."""

load("//komodo/private:action.bzl", _komodo_action = "komodo_action")
load(":compile.bzl", _komodo_doc = "komodo_doc", _komodo_jvm_compile = "komodo_jvm_compile")
load(":jvm.bzl", _komodo_jvm_binary = "komodo_jvm_binary", _komodo_jvm_import = "komodo_jvm_import", _komodo_jvm_library = "komodo_jvm_library", _komodo_jvm_test = "komodo_jvm_test")
load(":providers.bzl", _KomodoSourceInfo = "KomodoSourceInfo")
load(":sources.bzl", _komodo_sources = "komodo_sources")
load(":test.bzl", _komodo_test = "komodo_test")
load(":toolchain.bzl", _KomodoToolchainInfo = "KomodoToolchainInfo", _komodo_toolchain = "komodo_toolchain")

KomodoToolchainInfo = _KomodoToolchainInfo
komodo_action = _komodo_action
komodo_toolchain = _komodo_toolchain
KomodoSourceInfo = _KomodoSourceInfo
komodo_sources = _komodo_sources
komodo_test = _komodo_test

komodo_jvm_binary = _komodo_jvm_binary
komodo_jvm_import = _komodo_jvm_import
komodo_jvm_test = _komodo_jvm_test
komodo_jvm_compile = _komodo_jvm_compile

komodo_jvm_library = _komodo_jvm_library

komodo_doc = _komodo_doc
