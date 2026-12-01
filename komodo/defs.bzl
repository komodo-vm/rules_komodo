"""Public build rules for Komodo."""

load("//komodo/private:action.bzl", _komodo_action = "komodo_action")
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
