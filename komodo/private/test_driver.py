"""Bridge Bazel test runfiles and report destinations to the native CLI."""
import json
import os
from pathlib import Path
import subprocess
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
    if config["profile"] or config["coverage"]:
        outputs = Path(os.environ["TEST_UNDECLARED_OUTPUTS_DIR"])
    coverage = None
    if config["profile"]:
        args += ["--profile", str(outputs / "profile.json")]
    if os.environ.get("COVERAGE_DIR"):
        coverage = Path(os.environ["COVERAGE_DIR"]).absolute() / "komodo.dat"
    elif config["coverage"]:
        coverage = outputs / "coverage.lcov"
    if coverage:
        args += ["--lcov", str(coverage)]
    if config["classpath"]:
        args += ["--classpath", os.pathsep.join(locate(key) for key in config["classpath"])]
    sources = [locate(key) for key in config["sources"]]
    args += sources
    env = dict(os.environ, JAVA_HOME=str(Path(locate(config["java"])).parent.parent))
    if coverage:
        status = subprocess.run(args, env=env).returncode
        if status == 0 or coverage.exists():
            # Bazel's source manifest and downstream LCOV viewers use execroot paths.
            paths = dict(zip(sources, config["source_paths"]))
            lines = coverage.read_text().splitlines()
            for index, line in enumerate(lines):
                if line.startswith("SF:") and line[3:] in paths:
                    lines[index] = "SF:" + paths[line[3:]]
            coverage.write_text("".join(line + "\n" for line in lines))
        sys.exit(status if status >= 0 else 128 - status)
    # Replace the wrapper so Bazel owns timeout/signals and the actual exit code.
    os.execve(runtime, args, env)


if __name__ == "__main__":
    main()
