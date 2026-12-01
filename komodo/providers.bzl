"""Source metadata shared by tooling aspects and build rules."""

KomodoSourceInfo = provider(
    doc = "Owned Kotlin sources and tooling settings for one target.",
    fields = {
        "srcs": "depset of directly owned source Files.",
        "transitive_srcs": "depset of module sources including source dependencies for checking.",
        "java_runtime": "JavaRuntimeInfo for checking, or None to use the aspect's Java toolchain.",
        "format_style": "Formatter style.",
        "lint_rules": "Optional selected lint rule identifiers.",
        "include_generated": "Whether quality checks include generated sources.",
        "classpath": "depset of compile jars; current check CLI cannot consume these.",
    },
)
