"""Real rules_kotlin consumers, native protocol fixtures, and stock fallback."""
import hashlib
import json
import unittest
import zipfile
import integration_test

COMPILER = b'''#!/usr/bin/env python3
import json, os, pathlib, sys, zipfile
args=sys.argv[1:]
assert args[0] == 'compile'
assert os.environ.get('JAVA_HOME')
assert not os.environ.get('KOMODO_TEST_PARENT_SECRET')
for arg in args:
    if arg.endswith('.kt') and 'FAIL_NATIVE' in pathlib.Path(arg).read_text():
        sys.exit('native compilation rejected fixture')
with zipfile.ZipFile(args[args.index('-o')+1], 'w') as jar:
    jar.writestr('native-arguments.json', json.dumps(args))
'''

BUILD = '''
load("@rules_komodo//kotlin:jvm.bzl", "kt_jvm_library", "kt_jvm_binary", "kt_jvm_test", "kt_jvm_import")
load("@rules_komodo//kotlin:core.bzl", "kt_kotlinc_options")
load("@rules_komodo//kotlin:toolchain.bzl", "define_komodo_kt_toolchain")
load("@rules_kotlin//kotlin:jvm.bzl", upstream_library="kt_jvm_library")
load("@rules_java//java:defs.bzl", "java_import")
kt_kotlinc_options(name="native_options", x_lambdas="indy")
define_komodo_kt_toolchain(name="compatible", compatibility_fallback=True, jvm_target="17")
define_komodo_kt_toolchain(name="strict", jvm_target="17")
define_komodo_kt_toolchain(name="abi", compatibility_fallback=True, experimental_use_abi_jars=True, jvm_target="17")
define_komodo_kt_toolchain(name="native", compatibility_fallback=True,
    native_language_version="2.4", native_api_version="2.4", jdeps="disabled",
    kotlinc_options=":native_options", jvm_target="17")
kt_jvm_library(name="lib", srcs=["Hello.kt"], resources=["message.txt"])
upstream_library(name="upstream", srcs=["Hello.kt"])
kt_jvm_library(name="exports", exports=[":lib"])
kt_jvm_binary(name="run", main_class="HelloKt", runtime_deps=[":exports"])
kt_jvm_library(name="internal", srcs=["Internal.kt"])
upstream_library(name="friend", srcs=["Friend.kt"], associates=[":internal"])
kt_jvm_library(name="mixed", srcs=["Mixed.kt", "Helper.java"])
kt_jvm_library(name="bad", srcs=["Bad.kt"])
java_import(name="junit", jars=["@bazel_tools//tools/jdk:TestRunner_deploy.jar"])
kt_jvm_test(name="suite", srcs=["ExampleTest.kt"], test_class="ExampleTest", deps=[":junit"], size="small")
kt_jvm_import(name="imported", jars=[":lib.jar"])
'''


class KotlinTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        integration_test.IntegrationTest.setUpClass()
        cls.addClassCleanup(integration_test.IntegrationTest.tearDownClass)
        cls.harness = integration_test.IntegrationTest('runTest')

    def setUp(self):
        h = self.harness
        h.setUp()
        h.raw.write_bytes(COMPILER)
        h.write_module(sha256=hashlib.sha256(COMPILER).hexdigest(), compiler='komodo')
        module = h.workspace/'MODULE.bazel'
        module.write_text(module.read_text() + '''
bazel_dep(name="rules_kotlin", version="2.4.21")
bazel_dep(name="rules_java", version="9.9.0")
register_toolchains("//:compatible")
''')
        files = {
            'BUILD.bazel': BUILD,
            'Hello.kt': 'fun main() { println(object {}.javaClass.getResource("/message.txt")!!.readText().trim()) }\n',
            'message.txt': 'resource reached launcher\n',
            'Internal.kt': 'internal fun answer() = 42\n',
            'Friend.kt': 'fun friendAnswer() = answer()\n',
            'Helper.java': 'public class Helper { public static int answer() { return 42; } }\n',
            'Mixed.kt': 'fun mixed() = Helper.answer()\n',
            'Bad.kt': '// FAIL_NATIVE\nfun bad() = 1\n',
            'ExampleTest.kt': 'import org.junit.Test\nimport org.junit.Assert.assertEquals\nclass ExampleTest { @Test fun arithmetic() { assertEquals(4, 2 + 2) } }\n',
        }
        for name, text in files.items():
            (h.workspace/name).write_text(text)

    def test_facade_needs_no_direct_kotlin_dependency(self):
        h = self.harness
        module = h.workspace/'MODULE.bazel'
        module.write_text(module.read_text().replace('bazel_dep(name="rules_kotlin", version="2.4.21")', '').replace('bazel_dep(name="rules_java", version="9.9.0")', ''))
        (h.workspace/'BUILD.bazel').write_text("""
load("@rules_komodo//komodo:defs.bzl", "komodo_jvm_library", "komodo_jvm_binary")
load("@rules_komodo//kotlin:toolchain.bzl", "define_komodo_kt_toolchain")
define_komodo_kt_toolchain(name="compatible", compatibility_fallback=True, jvm_target="17")
komodo_jvm_library(name="lib", srcs=["Hello.kt"], resources=["message.txt"])
komodo_jvm_binary(name="run", main_class="HelloKt", runtime_deps=[":lib"])
""")
        output = h.bazel_command('run', '//:run')
        self.assertIn('resource reached launcher', output)

    def test_native_builder_serves_both_load_paths(self):
        h = self.harness
        output = h.bazel_command('build', '//:lib', '//:upstream', '//:imported', '--extra_toolchains=//:native')
        self.assertIn('rules_komodo: native compile', output)
        for target in ['lib', 'upstream']:
            with zipfile.ZipFile(h.workspace/f'bazel-bin/{target}.jar') as jar:
                args = json.loads(jar.read('native-arguments.json'))
                self.assertEqual('compile', args[0])
                self.assertIn('--classpath', args)
        with zipfile.ZipFile(h.workspace/'bazel-bin/lib.jar') as jar:
            self.assertEqual(b'resource reached launcher\n', jar.read('message.txt'))

    def test_fallback_binary_resources_exports_and_manifest_runfiles(self):
        output = self.harness.bazel_command('build', '//:run', '--enable_runfiles=no')
        self.assertIn('compatibility fallback', output)
        output = self.harness.bazel_command('run', '//:run')
        self.assertIn('resource reached launcher', output)

    def test_friends_and_mixed_java_use_fallback(self):
        output = self.harness.bazel_command('build', '//:friend', '//:mixed')
        self.assertIn('compatibility fallback', output)

    def test_abi_output_is_produced_by_stock_builder(self):
        h = self.harness
        output = h.bazel_command('build', '//:lib', '--extra_toolchains=//:abi')
        self.assertIn('compatibility fallback', output)
        with zipfile.ZipFile(h.workspace/'bazel-bin/lib-kt.abi.jar') as jar:
            self.assertIn('HelloKt.class', jar.namelist())
            self.assertNotIn('native-arguments.json', jar.namelist())

    def test_junit_runner_and_xml(self):
        h = self.harness
        h.bazel_command('test', '//:suite', '--test_output=errors')
        xml = (h.workspace/'bazel-testlogs/suite/test.xml').read_text()
        self.assertIn('arithmetic', xml)

    def test_missing_adapter_never_silently_uses_stock(self):
        h = self.harness
        module = h.workspace/'MODULE.bazel'
        module.write_text(module.read_text().replace('register_toolchains("//:compatible")', ''))
        output = h.bazel_command('build', '//:lib', success=False)
        self.assertIn('selected Kotlin toolchain is not Komodo-backed', output)

    def test_fallback_requires_opt_in(self):
        output = self.harness.bazel_command('build', '//:lib', '--extra_toolchains=//:strict', success=False)
        self.assertIn('enable compatibility_fallback', output)

    def test_native_failure_is_never_retried(self):
        output = self.harness.bazel_command('build', '//:bad', '--extra_toolchains=//:native', success=False)
        self.assertIn('native compilation rejected fixture', output)
        self.assertNotIn('compatibility fallback for', output)


if __name__ == '__main__':
    unittest.main(verbosity=2)
