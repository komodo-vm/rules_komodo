"""Run source tools on private copies: sandbox inputs may be symlinks."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


def main():
    config = json.loads(Path(sys.argv[1]).read_text())
    compiler = str(Path(config["compiler"]).resolve())
    report = Path(config["report"]).absolute()
    env = dict(os.environ, JAVA_HOME=str(Path(config["java_home"]).resolve()))
    commands = {
        "fmt": ["--frontend", "substrate", "fmt", "--check", "--style", config["style"]],
        "lint": ["--frontend", "substrate", "check", "--lint"],
        "check": ["check"],
    }
    args = commands[config["mode"]]
    if config["mode"] == "lint":
        for rule in config["rules"]:
            args += ["--rule", rule]
    with tempfile.TemporaryDirectory(prefix="komodo-quality-") as scratch:
        copies = []
        for source in config["sources"]:
            # Execution paths are relative to the execroot, including generated files.
            path = Path(source)
            if path.is_absolute() or ".." in path.parts:
                raise ValueError("source must be an execroot-relative path")
            destination = Path(scratch) / path
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(path, destination)
            copies.append(str(path))
        result = subprocess.run([compiler, *args, *copies], cwd=scratch, env=env,
                                capture_output=True, text=True)
        stdout = result.stdout.replace(scratch + os.sep, "")
        stderr = result.stderr.replace(scratch + os.sep, "")
        report.write_text(json.dumps({"mode": config["mode"], "sources": copies,
                                     "exit_code": result.returncode,
                                     "stdout": stdout, "stderr": stderr}, indent=2) + "\n")
        print(stdout, end="")
        print(stderr, end="", file=sys.stderr)
        return result.returncode


if __name__ == "__main__":
    sys.exit(main())
