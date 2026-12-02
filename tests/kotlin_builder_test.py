"""Protocol boundary tests: unsupported requests must never change semantics."""
import importlib.util
from pathlib import Path
import tempfile
import unittest

spec = importlib.util.spec_from_file_location('builder', Path(__file__).resolve().parents[1] / 'komodo/private/kotlin_builder.py')
builder = importlib.util.module_from_spec(spec)
spec.loader.exec_module(builder)


class BuilderTest(unittest.TestCase):
    def setUp(self):
        self.config = {'native_language_version': '2.4', 'native_api_version': '2.4'}
        self.values = {
            'build_kotlin': ['true'], 'instrument_coverage': ['false'],
            'strict_kotlin_deps': ['off'], 'reduced_classpath_mode': ['NONE'],
            'kotlin_language_version': ['2.4'], 'kotlin_api_version': ['2.4'],
            'kotlin_module_name': ['module'], 'kotlin_jvm_target': ['17'],
            'sources': ['dir with spaces/Hello.kt'], 'output': ['out.jar'],
            'plugins_payload': ['[]'],
        }

    def test_supported_request(self):
        self.assertIsNone(builder.unsupported(self.config, self.values))

    def test_protocol_preserves_spaces_and_empty_values(self):
        with tempfile.TemporaryDirectory() as scratch:
            params = Path(scratch) / 'arguments with spaces'
            params.write_text('--sources\ndir with spaces/Hello.kt\n--kotlin_debug_tags\n--output\nout.jar\n')
            values, reason = builder.parse_request(['--flagfile=' + str(params)])
        self.assertIsNone(reason)
        self.assertEqual(['dir with spaces/Hello.kt'], values['sources'])
        self.assertEqual([], values['kotlin_debug_tags'])

    def test_new_protocol_flags_are_not_silently_ignored(self):
        self.assertIn('unknown', builder.parse_request(['--future_capability', 'true'])[1])

    def test_features_require_fallback(self):
        for field, value in {
            'abi_jar': ['abi.jar'], 'kotlin_output_jdeps': ['a.jdeps'],
            'kotlin_friend_paths': ['friend.jar'], 'source_jars': ['generated.srcjar'],
            'kotlin_passthrough_flags': ['-Werror'], 'processors': ['Processor'],
            'instrument_coverage': ['true'], 'strict_kotlin_deps': ['error'],
            'sources': ['A.kt', 'B.java'], 'kotlin_language_version': ['2.3'],
            'plugins_payload': ['[{"id":"plugin"}]'],
        }.items():
            with self.subTest(field=field):
                values = dict(self.values, **{field: value})
                self.assertIsNotNone(builder.unsupported(self.config, values))

    def test_no_native_capabilities_are_assumed(self):
        self.assertIsNotNone(builder.unsupported({}, self.values))


if __name__ == '__main__':
    unittest.main(verbosity=2)
