"""Bridge Bazel test runfiles and report destinations to the native CLI."""
import json
import os
from pathlib import Path
import sys

from python.runfiles import runfiles


def main():
    if os.environ.get("TESTBRIDGE_TEST_ONLY") or os.environ.get("TEST_FILTER"):
        sys.exit("This runtime has no test-filter interface; select a smaller komodo_test target.")
    if int(os.environ.get("TEST_TOTAL_SHARDS", "1")) > 1:
        sys.exit("This runtime has no test-sharding interface; use separate komodo_test targets.")
    if len(sys.argv) != 2:
        sys.exit("Extra --test_arg values are not supported; configure the komodo_test attributes.")
    config = json.loads(Path(sys.argv[1]).read_text())
    locator = runfiles.Create()

    def locate(key):
        result = locator.Rlocation(key)
        if not result or not Path(result).is_file():
            raise FileNotFoundError("Missing declared test runfile: " + key)
        return str(Path(result).absolute())

    runtime = locate(config["runtime"])
    # Preserve the distribution runfiles tree; resolving the executable alone
    # can detach it from adjacent bundled files.
    args = [runtime]
    if config["frontend"]:
        args += ["--frontend", config["frontend"]]
    args += ["test"]
    if not config["power_assert"]:
        args += ["--no-power-assert"]
    xml = os.environ.get("XML_OUTPUT_FILE")
    if xml:
        args += ["--junit-xml", str(Path(xml).absolute())]
    if config["classpath"]:
        args += ["--classpath", os.pathsep.join(locate(key) for key in config["classpath"])]
    args += [locate(key) for key in config["sources"]]
    env = dict(os.environ, JAVA_HOME=str(Path(locate(config["java"])).parent.parent))
    # Replace the wrapper so Bazel owns timeout/signals and the actual exit code.
    os.execve(runtime, args, env)


if __name__ == "__main__":
    main()
