"""One-shot rules_kotlin builder adapter. Unsupported contracts fail closed."""
import json
import os
from pathlib import Path
import re
import sys
import subprocess
import tempfile


# Only understood protocol fields are accepted. New upstream options must not
# silently disappear when rules_kotlin is upgraded by a consuming module.
FIELDS = {
    'target_label', 'rule_kind', 'kotlin_module_name', 'kotlin_jvm_target',
    'kotlin_api_version', 'kotlin_language_version', 'kotlin_debug_tags',
    'output', 'abi_jar', 'kotlin_output_jdeps', 'kotlin_passthrough_flags',
    'javacopts', 'direct_dependencies', 'strict_kotlin_deps', 'classpath',
    'reduced_classpath_mode', 'sources', 'source_jars', 'deps_artifacts',
    'kotlin_friend_paths', 'instrument_coverage', 'processors', 'processorpath',
    'plugins_payload', 'build_kotlin',
}


def parse_request(arguments):
    expanded = []
    for argument in arguments:
        if argument.startswith('--flagfile='):
            # rules_kotlin uses Bazel's multiline format, not shell quoting.
            expanded.extend(Path(argument.partition('=')[2]).read_text().splitlines())
        else:
            expanded.append(argument)
    values = {}
    key = None
    for argument in expanded:
        if argument.startswith('--'):
            key, equal, value = argument[2:].partition('=')
            if key not in FIELDS:
                return {}, 'unknown builder option --' + key
            if key in values:
                return {}, 'repeated builder option --' + key
            values[key] = [value] if equal else []
        elif key is None:
            return {}, 'unrecognized builder argument'
        else:
            values[key].append(argument)
    return values, None


def unsupported(config, values):
    if config.get('force_fallback'):
        return config['force_fallback']
    for field in ['abi_jar', 'kotlin_output_jdeps', 'source_jars', 'kotlin_friend_paths',
                  'processors', 'processorpath', 'kotlin_debug_tags']:
        if values.get(field):
            return 'unsupported native capability: ' + field
    # These are the K2 backend defaults for the supported Kotlin 2.x CLI.
    # rules_kotlin defaults to class lambdas: that request must use fallback.
    defaults = {'-Xlambdas=indy', '-Xsam-conversions=indy'}
    if any(flag not in defaults for flag in values.get('kotlin_passthrough_flags', [])):
        return 'non-default Kotlin compiler options require the compatibility builder'
    if values.get('plugins_payload'):
        payload = json.loads(' '.join(values['plugins_payload']))
        if payload not in ([], {'plugins': []}):
            return 'compiler plugins require the compatibility builder'
    for field, expected in [('build_kotlin', 'true'), ('instrument_coverage', 'false'),
                            ('strict_kotlin_deps', 'off'), ('reduced_classpath_mode', 'NONE')]:
        if values.get(field) != [expected]:
            return 'unsupported ' + field + ' setting'
    for field in ['language_version', 'api_version']:
        native = config.get('native_' + field)
        if not native or values.get('kotlin_' + field) != [native]:
            return 'requested ' + field + ' differs from the declared native compiler default'
    sources = values.get('sources', [])
    if not sources or any(not source.endswith('.kt') for source in sources):
        return 'native bridge requires Kotlin-only source files'
    module = values.get('kotlin_module_name', [])
    if len(module) != 1 or not re.fullmatch(r'[A-Za-z_][A-Za-z0-9_-]*', module[0]):
        return 'module name is outside the native compiler contract'
    for field in ['output', 'kotlin_jvm_target']:
        if len(values.get(field, [])) != 1:
            return 'missing or ambiguous ' + field
    return None


def main():
    from python.runfiles import runfiles

    config = json.loads(Path(sys.argv[1]).read_text())
    original = sys.argv[2:]
    locator = runfiles.Create()

    def locate(key):
        path = locator.Rlocation(key)
        if not path or not Path(path).is_file():
            raise FileNotFoundError('Missing declared builder runfile: ' + key)
        return str(Path(path).absolute())

    values, reason = parse_request(original)
    reason = reason or unsupported(config, values)
    java = locate(config['java'])
    env = dict(os.environ, JAVA_HOME=str(Path(java).parent.parent), JAVABIN=java)
    label = ' '.join(values.get('target_label', ['unknown target']))
    if reason:
        if not config.get('fallback'):
            sys.exit('rules_komodo: ' + label + ': ' + reason +
                     '; enable compatibility_fallback on the Kotlin toolchain to use the stock builder')
        print('rules_komodo: compatibility fallback for ' + label + ': ' + reason, file=sys.stderr, flush=True)
        executable = locate(config['fallback'])
        # Preserve the original protocol and param file byte-for-byte. Never
        # retry a failed native compilation with a different compiler.
        # Java's manifest-mode launcher insists on JAVA_RUNFILES/MANIFEST,
        # whereas Bazel tools may supply a sibling .runfiles_manifest. Adapt
        # that layout without writing into the action's read-only runfiles.
        directory = env.get('RUNFILES_DIR', '')
        manifests = [env.get('RUNFILES_MANIFEST_FILE', ''), directory + '_manifest']
        manifest = next((Path(p).absolute() for p in manifests if p and Path(p).is_file()), None)
        if not (Path(directory) / 'MANIFEST').is_file():
            with tempfile.TemporaryDirectory(prefix='komodo-builder-runfiles-') as scratch:
                root = Path(scratch)
                if manifest:
                    (root / 'MANIFEST').symlink_to(manifest)
                else:
                    # Sandbox tool runfiles can contain the complete tree but
                    # no manifest at all. Materialize only declared file keys.
                    (root / 'MANIFEST').write_text(''.join(
                        key + ' ' + locate(key) + '\n' for key in config['fallback_files']))
                if directory and Path(directory).is_dir():
                    for entry in Path(directory).iterdir():
                        if entry.name != 'MANIFEST':
                            (root / entry.name).symlink_to(entry.absolute())
                env['JAVA_RUNFILES'] = str(root)
                sys.exit(subprocess.call([executable, *original], env=env))
        os.execve(executable, [executable, *original], env)
    executable = locate(config['compiler'])
    args = [executable, 'compile', values['kotlin_module_name'][0], *values['sources'],
            '--emit', 'jvm', '--jvm-target', values['kotlin_jvm_target'][0]]
    if values.get('classpath'):
        args += ['--classpath', os.pathsep.join(values['classpath'])]
    args += ['-o', values['output'][0]]
    print('rules_komodo: native compile ' + label, file=sys.stderr, flush=True)
    os.execve(executable, args, env)


if __name__ == '__main__':
    main()
