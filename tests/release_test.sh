#!/usr/bin/env bash
# Exercise the default release from the hello consumer using licensed download
# credentials or a local copy of the release archive in KOMODO_RELEASE_ARCHIVE.
set -euo pipefail
cd "$(dirname "$0")/../examples/hello"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
cache=${RULES_KOMODO_TEST_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/rules_komodo/bazel}
if [[ -d /build/caches && -z "${RULES_KOMODO_TEST_CACHE:-}" ]]; then
  cache=/build/caches/bazel/rules_komodo
fi
flags=(--symlink_prefix="$scratch/bazel-" --repository_cache="$cache/repository")
if [[ -n "${KOMODO_RELEASE_ARCHIVE:-}" ]]; then
  ln -s "$(realpath "$KOMODO_RELEASE_ARCHIVE")" "$scratch/linux_x86_64"
  flags+=(--distdir="$scratch")
fi
run() {
  local command=$1
  shift
  "${BAZEL:-bazelisk}" --output_user_root="$cache/release-${USE_BAZEL_VERSION:-$(cat .bazelversion)}" "$command" "${flags[@]}" "$@"
}

run build //:hello //:docs
grep -Fq 'fun main()' "$scratch/bazel-bin/hello.md"
for mode in fmt lint check; do
  run build //:quality "--aspects=@rules_komodo//komodo:aspects.bzl%komodo_${mode}_aspect" \
    "--output_groups=komodo_$mode"
  python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); assert r["exit_code"] == 0 and r["sources"] == ["Hello.kt"]' \
    "$scratch/bazel-bin/quality.komodo-$mode.json"
done
run test //:hello_test --nozip_undeclared_test_outputs --test_output=errors
python3 - "$scratch/bazel-testlogs/hello_test" <<'PY'
import json
from pathlib import Path
import sys
import xml.etree.ElementTree as ET

logs = Path(sys.argv[1])
assert any("arithmetic" in case.get("name", "") for case in ET.parse(logs / "test.xml").iter("testcase"))
outputs = logs / "test.outputs"
assert any("arithmetic" in row["root_name"] for row in json.loads((outputs / "profile.json").read_text())["profile"])
assert "FNDA:1,arithmetic" in (outputs / "coverage.lcov").read_text()
PY
run coverage --instrument_test_targets //:hello_test --combined_report=lcov --test_output=errors
grep -Fxq 'SF:HelloTest.kt' "$scratch/bazel-out/_coverage/_coverage_report.dat"
grep -Fq 'FNDA:1,arithmetic' "$scratch/bazel-out/_coverage/_coverage_report.dat"
