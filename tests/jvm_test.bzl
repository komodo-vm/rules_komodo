"""Analysis coverage for JVM classpaths, JDK inputs, and JavaInfo propagation."""

load("@rules_java//java:defs.bzl", "java_runtime")
load("@rules_java//java/common:java_common.bzl", "java_common")
load("@rules_java//java/common:java_info.bzl", "JavaInfo")
load("//komodo:jvm.bzl", "komodo_jvm_library")
load("//komodo:toolchain.bzl", "komodo_toolchain")

_ActionsInfo = provider("Actions exposed to analysis assertions.", fields = {"actions": "List of target actions."})

def _actions_impl(target, _ctx):
    return [_ActionsInfo(actions = target.actions)]

_actions = aspect(implementation = _actions_impl)

def _fixtures_impl(ctx):
    for output in ctx.outputs.outs:
        ctx.actions.write(output, "analysis fixture\n", is_executable = True)
    return [DefaultInfo(files = depset(ctx.outputs.outs))]

_fixtures = rule(
    implementation = _fixtures_impl,
    attrs = {"outs": attr.output_list()},
)

def _jar_impl(ctx):
    return [
        JavaInfo(
            output_jar = ctx.file.jar,
            compile_jar = ctx.file.jar,
            deps = [target[JavaInfo] for target in ctx.attr.deps],
        ),
        DefaultInfo(files = depset([ctx.file.jar])),
    ]

_jar = rule(
    implementation = _jar_impl,
    attrs = {
        "deps": attr.label_list(providers = [JavaInfo]),
        "jar": attr.label(allow_single_file = [".jar"]),
    },
)

def _check(failures, condition, message):
    if not condition:
        failures.append(message)

def _jvm_analysis_test_impl(ctx):
    target = ctx.attr.target
    failures = []
    actions = [action for action in target[_ActionsInfo].actions if action.mnemonic == "KomodoJvmCompile"]
    _check(failures, len(actions) == 1, "expected one JVM compilation action")
    if actions:
        action = actions[0]
        argv = action.argv
        _check(failures, argv[0].endswith("/komodoc"), "must invoke the compiler executable")
        _check(failures, argv[1:3] == ["compile", "example_module"], "must pass the module name")
        _check(failures, "--emit" in argv and argv[argv.index("--emit") + 1] == "jvm", "must select JVM output")
        _check(failures, "--jvm-target" in argv and argv[argv.index("--jvm-target") + 1] == "17", "must set bytecode target")
        inputs = {file.basename: True for file in action.inputs.to_list()}
        for required in ["Example.kt", "direct.jar", "transitive.jar", "stdlib.jar", "java", "modules", "komodoc", "companion.dat"]:
            _check(failures, required in inputs, "missing action input: " + required)
        _check(failures, "runtime.jar" not in inputs, "runtime-only dependency entered the compilation")
        classpath = argv[argv.index("--classpath") + 1]
        for required in ["direct.jar", "transitive.jar", "stdlib.jar"]:
            _check(failures, required in classpath, "missing compilation classpath entry: " + required)
        _check(failures, "runtime.jar" not in classpath, "runtime-only dependency entered the classpath")
        java_runtime_info = ctx.attr.java_runtime[java_common.JavaRuntimeInfo]
        _check(failures, action.env == {"JAVA_HOME": java_runtime_info.java_home}, "must use only the declared JDK environment")
        action_paths = [file.path for file in action.inputs.to_list()]
        _check(failures, all([file.path in action_paths for file in java_runtime_info.files.to_list()]), "must declare every JDK file")

    info = target[JavaInfo]
    runtime = [file.basename for file in info.transitive_runtime_jars.to_list()]
    compile_jars = [file.basename for file in info.transitive_compile_time_jars.to_list()]
    for required in [ctx.attr.library_name + ".jar", "direct.jar", "transitive.jar", "stdlib.jar", "runtime.jar"]:
        _check(failures, required in runtime, "missing propagated runtime jar: " + required)
    _check(failures, "stdlib.jar" in compile_jars, "stdlib must be available to downstream compilation")
    _check(failures, "runtime.jar" not in compile_jars, "runtime dependency must stay off downstream compile classpaths")
    return [AnalysisTestResultInfo(success = not failures, message = "\n".join(failures))]

_jvm_analysis_test = rule(
    implementation = _jvm_analysis_test_impl,
    attrs = {
        "java_runtime": attr.label(cfg = "exec", providers = [java_common.JavaRuntimeInfo]),
        "library_name": attr.string(),
        "target": attr.label(aspects = [_actions], providers = [JavaInfo]),
    },
    test = True,
    analysis_test = True,
)

def jvm_test_suite(name):
    """Declares an analysis test; select :<name>_toolchain with --extra_toolchains.

    Args:
        name: Name of the analysis test and prefix for its fixtures.
    """
    root = name + "_fixtures/"
    _fixtures(
        name = name + "_files",
        outs = [root + path for path in [
            "Example.kt",
            "direct.jar",
            "transitive.jar",
            "stdlib.jar",
            "runtime.jar",
            "jdk/bin/java",
            "jdk/lib/modules",
            "komodo",
            "komodoc",
            "companion.dat",
        ]],
        tags = ["manual"],
    )
    for jar_name in ["transitive", "stdlib", "runtime", "direct"]:
        _jar(
            name = name + "_" + jar_name,
            jar = root + jar_name + ".jar",
            deps = [":" + name + "_transitive"] if jar_name == "direct" else [],
            tags = ["manual"],
        )
    java_runtime(
        name = name + "_jdk",
        java = root + "jdk/bin/java",
        srcs = [root + "jdk/lib/modules"],
        version = 21,
        tags = ["manual"],
    )
    komodo_toolchain(
        name = name + "_toolchain_impl",
        executable = root + "komodo",
        compiler = root + "komodoc",
        files = [root + "companion.dat"],
        tags = ["manual"],
    )
    native.toolchain(
        name = name + "_toolchain",
        toolchain = ":" + name + "_toolchain_impl",
        toolchain_type = "//komodo:toolchain_type",
    )
    library_name = name + "_library"
    komodo_jvm_library(
        name = library_name,
        srcs = [root + "Example.kt"],
        deps = [":" + name + "_direct"],
        runtime_deps = [":" + name + "_runtime"],
        java_runtime = ":" + name + "_jdk",
        stdlib = ":" + name + "_stdlib",
        module_name = "example_module",
        tags = ["manual"],
    )
    _jvm_analysis_test(
        name = name,
        size = "small",
        target = ":" + library_name,
        library_name = library_name,
        java_runtime = ":" + name + "_jdk",
    )
