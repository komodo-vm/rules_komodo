"""JVM compilation with standard JavaInfo interoperability."""

load("@rules_java//java/common:java_common.bzl", "java_common")
load("@rules_java//java/common:java_info.bzl", "JavaInfo")
load(":providers.bzl", "KomodoSourceInfo")

_TOOLCHAIN = "//komodo:toolchain_type"

def _komodo_jvm_compile_impl(ctx):
    if not ctx.files.srcs or any([source.extension != "kt" for source in ctx.files.srcs]):
        fail("srcs must resolve to one or more Kotlin .kt files")
    toolchain = ctx.toolchains[_TOOLCHAIN]
    compiler = getattr(toolchain, "compiler", None)
    if compiler == None:
        fail("komodo_jvm_compile requires a toolchain with compiler set to the distribution's komodoc executable")

    java_runtime = ctx.attr.java_runtime[java_common.JavaRuntimeInfo]
    dependencies = [target[JavaInfo] for target in ctx.attr.deps] + [ctx.attr.stdlib[JavaInfo]]
    classpath = depset(transitive = [info.transitive_compile_time_jars for info in dependencies])
    output = ctx.actions.declare_file(ctx.label.name + ".jar")
    args = ctx.actions.args()
    args.add("compile")
    args.add(ctx.attr.module_name or ctx.label.name)
    args.add_all(ctx.files.srcs)
    args.add("--emit", "jvm")
    args.add("--jvm-target", ctx.attr.jvm_target)
    args.add_joined("--classpath", classpath, join_with = ctx.configuration.host_path_separator)
    args.add("-o", output)
    ctx.actions.run(
        executable = compiler,
        arguments = [args],
        inputs = depset(ctx.files.srcs, transitive = [classpath, java_runtime.files]),
        tools = toolchain.files,
        outputs = [output],
        env = {"JAVA_HOME": java_runtime.java_home},
        use_default_shell_env = False,
        mnemonic = "KomodoJvmCompile",
        progress_message = "Compiling JVM library %{label}",
        toolchain = _TOOLCHAIN,
    )
    info = JavaInfo(
        output_jar = output,
        compile_jar = output,
        deps = dependencies,
        runtime_deps = [target[JavaInfo] for target in ctx.attr.runtime_deps],
    )
    return [
        info,
        KomodoSourceInfo(
            srcs = depset(ctx.files.srcs),
            transitive_srcs = depset(ctx.files.srcs, transitive = [dep[KomodoSourceInfo].transitive_srcs for dep in ctx.attr.deps if KomodoSourceInfo in dep]),
            java_runtime = java_runtime,
            format_style = "google",
            lint_rules = [],
            include_generated = False,
            classpath = depset(transitive = [target[JavaInfo].transitive_compile_time_jars for target in ctx.attr.deps]),
        ),
        DefaultInfo(
            files = depset([output]),
            runfiles = ctx.runfiles(files = info.transitive_runtime_jars.to_list()),
        ),
    ]

komodo_jvm_compile = rule(
    implementation = _komodo_jvm_compile_impl,
    attrs = {
        "deps": attr.label_list(
            providers = [JavaInfo],
            doc = "Compile dependencies, including rules_elide Java and Kotlin libraries.",
        ),
        "java_runtime": attr.label(
            mandatory = True,
            providers = [java_common.JavaRuntimeInfo],
            cfg = "exec",
            doc = "Declared JDK for compilation, such as a rules_graalvm distribution's :jdk target.",
        ),
        "jvm_target": attr.string(default = "17", doc = "JVM bytecode target supported by the selected compiler."),
        "module_name": attr.string(doc = "Compiler module name; defaults to the target name."),
        "runtime_deps": attr.label_list(
            providers = [JavaInfo],
            doc = "Runtime-only Java dependencies propagated to JVM and native-image consumers.",
        ),
        "srcs": attr.label_list(
            mandatory = True,
            allow_empty = False,
            allow_files = [".kt"],
            doc = "Kotlin source files for this module.",
        ),
        "stdlib": attr.label(
            mandatory = True,
            providers = [JavaInfo],
            doc = "JavaInfo for the Kotlin standard library matching the compiler distribution.",
        ),
    },
    toolchains = [_TOOLCHAIN],
    provides = [JavaInfo],
    doc = "Compiles a JVM jar consumable by Java rules, rules_elide, and rules_graalvm native_image.",
)

def _doc_impl(ctx):
    tc = ctx.toolchains[_TOOLCHAIN]
    if not tc.compiler:
        fail("komodo_doc requires a toolchain compiler")
    jdk = ctx.attr.java_runtime[java_common.JavaRuntimeInfo]
    out = ctx.outputs.out
    if out.extension not in ["html", "md", "txt", "jar"]:
        fail("out must end in .html, .md, .txt, or .jar")
    args = ctx.actions.args()
    args.add("doc")
    args.add(ctx.label.name)
    args.add_all(ctx.files.srcs)
    args.add("-o", out)
    ctx.actions.run(
        executable = tc.compiler,
        arguments = [args],
        inputs = depset(ctx.files.srcs, transitive = [jdk.files]),
        tools = tc.files,
        outputs = [out],
        env = {"JAVA_HOME": jdk.java_home},
        mnemonic = "KomodoDoc",
        toolchain = _TOOLCHAIN,
    )

komodo_doc = rule(
    implementation = _doc_impl,
    attrs = {
        "srcs": attr.label_list(allow_files = [".kt"], mandatory = True, allow_empty = False),
        "out": attr.output(mandatory = True),
        "java_runtime": attr.label(default = "@rules_java//toolchains:current_java_runtime", providers = [java_common.JavaRuntimeInfo], cfg = "exec"),
    },
    toolchains = [_TOOLCHAIN],
    doc = "Generate Kotlin API documentation using komodoc doc.",
)
