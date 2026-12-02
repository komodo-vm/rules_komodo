"""Exercise tooling aspects and native test wiring from an external consumer."""
import hashlib
from pathlib import Path
import unittest
import integration_test

MOCK = b'''#!/bin/sh
set -eu
if [ "${1:-}" = --frontend ]; then shift 2; fi
mode="$1"; shift
xml=
for input in "$@"; do
    if [ -L "$input" ] && [ "$mode" != test ]; then
        echo 'source tool received a symlink' >&2; exit 2
    fi
done
while [ "$#" -gt 0 ]; do
    case "$1" in
        --junit-xml) xml="$2"; shift 2 ;;
        --style|--rule|--classpath) shift 2 ;;
        --check|--lint|--no-power-assert) shift ;;
        *)
            [ -f "$1" ] || exit 3
            while IFS= read -r line || [ -n "$line" ]; do
                case "$line" in *FAIL*) echo 'fixture rejected source' >&2; exit 1 ;; esac
            done < "$1"
            shift ;;
    esac
done
if [ -n "$xml" ]; then
    printf '%s\n' '<testsuite tests="1" failures="0"><testcase name="fixture"/></testsuite>' > "$xml"
fi
'''


class QualityTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        integration_test.IntegrationTest.setUpClass()
        cls.addClassCleanup(integration_test.IntegrationTest.tearDownClass)
        cls.harness = integration_test.IntegrationTest('runTest')

    def setUp(self):
        h = self.harness
        h.setUp()
        h.raw.write_bytes(MOCK)
        h.write_module(sha256=hashlib.sha256(MOCK).hexdigest(), compiler='komodo')
        (h.workspace/'One.kt').write_text('fun one() = 1\n')
        (h.workspace/'Two.kt').write_text('fun two() = 2\n')
        (h.workspace/'Bad.kt').write_text('// FAIL\n')
        (h.workspace/'BUILD.bazel').write_text('''
load("@rules_komodo//komodo:defs.bzl", "komodo_sources", "komodo_test")
komodo_sources(name="one", srcs=["One.kt"])
komodo_sources(name="two", srcs=["Two.kt"], deps=[":one"])
komodo_sources(name="bad", srcs=["Bad.kt"])
komodo_test(name="suite", srcs=["One.kt"], data=["data.txt"])
komodo_test(name="failed_suite", srcs=["Bad.kt"])
''')

    def test_all_aspects_traverse_dependencies_without_mutation(self):
        h = self.harness
        for mode in ['fmt', 'check', 'lint']:
            h.bazel_command('build', '//:two',
                f'--aspects=@rules_komodo//komodo:aspects.bzl%komodo_{mode}_aspect',
                f'--output_groups=komodo_{mode}', '--spawn_strategy=sandboxed')
            for target in ['one', 'two']:
                self.assertTrue((h.workspace/f'bazel-bin/{target}.komodo-{mode}.json').exists())
        self.assertEqual((h.workspace/'One.kt').read_text(), 'fun one() = 1\n')
        self.assertEqual((h.workspace/'Two.kt').read_text(), 'fun two() = 2\n')

    def test_aspect_failures_propagate(self):
        h = self.harness
        for mode in ['fmt', 'check', 'lint']:
            output = h.bazel_command('build', '//:bad',
                f'--aspects=@rules_komodo//komodo:aspects.bzl%komodo_{mode}_aspect',
                f'--output_groups=komodo_{mode}', success=False)
            self.assertIn('fixture rejected source', output)

    def test_native_runner_pass_fail_and_xml(self):
        h = self.harness
        h.bazel_command('test', '//:suite', '--test_output=errors')
        xml = h.workspace/'bazel-testlogs/suite/test.xml'
        self.assertIn('testcase', xml.read_text())
        output = h.bazel_command('test', '//:failed_suite', '--test_output=errors', success=False)
        self.assertIn('fixture rejected source', output)

    def test_source_adapter_handles_ordinary_rule_sources(self):
        h = self.harness
        build = h.workspace/'BUILD.bazel'
        build.write_text(build.read_text() + '\nfilegroup(name="plain", srcs=["One.kt"])\n')
        h.bazel_command('build', '//:plain', '--aspects=@rules_komodo//komodo:aspects.bzl%komodo_fmt_aspect', '--output_groups=komodo_fmt')
        self.assertTrue((h.workspace/'bazel-bin/plain.komodo-fmt.json').exists())

    def test_aspects_follow_associate_sources(self):
        h = self.harness
        (h.workspace/'associated.bzl').write_text("""
def _impl(ctx):
    return [DefaultInfo(files=depset(ctx.files.srcs))]
associated = rule(implementation=_impl, attrs={
    "srcs": attr.label_list(allow_files=True),
    "associates": attr.label_list(),
})
""")
        build = h.workspace/'BUILD.bazel'
        build.write_text('load(":associated.bzl", "associated")\n' + build.read_text() +
                         '\nassociated(name="friend", srcs=["Two.kt"], associates=[":one"])\n')
        (h.workspace/'One.kt').write_text('// FAIL\n')
        output = h.bazel_command('build', '//:friend',
            '--aspects=@rules_komodo//komodo:aspects.bzl%komodo_check_aspect',
            '--output_groups=komodo_check', success=False)
        self.assertIn('fixture rejected source', output)

    def test_manifest_only_runfiles(self):
        self.harness.bazel_command('test', '//:suite', '--enable_runfiles=no', '--test_output=errors')

    def test_sharding_is_rejected_at_analysis(self):
        build = self.harness.workspace / 'BUILD.bazel'
        build.write_text(build.read_text() + '\nkomodo_test(name="sharded", srcs=["One.kt"], shard_count=2)\n')
        output = self.harness.bazel_command('test', '//:sharded', success=False)
        self.assertIn('no test-sharding interface', output)

    def test_source_change_invalidates_transitive_aspect(self):
        h = self.harness
        flags = ['--aspects=@rules_komodo//komodo:aspects.bzl%komodo_fmt_aspect', '--output_groups=komodo_fmt']
        h.bazel_command('build', '//:two', *flags)
        (h.workspace/'One.kt').write_text('// FAIL\n')
        output = h.bazel_command('build', '//:two', *flags, success=False)
        self.assertIn('fixture rejected source', output)

    def test_filter_is_not_silently_ignored(self):
        output = self.harness.bazel_command('test', '//:suite', '--test_filter=one', '--test_output=errors', success=False)
        self.assertIn('no test-filter interface', output)


if __name__ == '__main__':
    unittest.main(verbosity=2)
