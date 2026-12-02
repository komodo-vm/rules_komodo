#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

buildifier -mode=check -lint=warn -r .
python3 tests/integration_test.py
python3 tests/auth_test.py
python3 tests/credential_helper_test.py
python3 tests/quality_test.py
python3 tests/kotlin_builder_test.py
python3 tests/kotlin_test.py

bazel_bin="${BAZEL:-bazelisk}"
if [[ -n "${RULES_KOMODO_TEST_CACHE:-}" ]]; then
  cache_dir="$RULES_KOMODO_TEST_CACHE"
elif [[ -d /build/caches ]]; then
  cache_dir=/build/caches/bazel/rules_komodo
else
  cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/rules_komodo/bazel"
fi
mkdir -p "$cache_dir"
"$bazel_bin" --ignore_all_rc_files --output_user_root="$cache_dir/analysis-${USE_BAZEL_VERSION:-default}" \
  test --enable_bzlmod --symlink_prefix=/ --test_output=errors //tests:jvm
