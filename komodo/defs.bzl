"""Public build rules for Komodo."""

load("//komodo/private:action.bzl", _komodo_action = "komodo_action")
load(":toolchain.bzl", _KomodoToolchainInfo = "KomodoToolchainInfo", _komodo_toolchain = "komodo_toolchain")

KomodoToolchainInfo = _KomodoToolchainInfo
komodo_action = _komodo_action
komodo_toolchain = _komodo_toolchain
