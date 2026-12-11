# Hello sample

This independent Bazel workspace compiles and runs a small program using the
rules in the checkout. It currently selects a Linux x86-64 distribution.

1. Configure the [Cloud credential helper](../../docs/authentication.md) for Komodo 0.3.0 on Linux x86-64. To use a downloaded release archive, add
   `urls = {"linux_x86_64": "file:///absolute/path/komodo-0.3.0-linux-amd64.tar.gz"}`
   to the existing `komodo.release(...)` in `MODULE.bazel`. Both paths use the built-in checksum.
2. Set `JAVA_HOME` to a compatible JDK (tested with JDK 25).
3. Run from this directory:

   ```sh
   bazel build //:hello
   bazel run //:run
   ```

Expected output: `Hello, world!`.

From the same directory, generate API documentation, run the native test, and
collect line coverage and a CPU profile:

```sh
bazel build //:docs
bazel test --nozip_undeclared_test_outputs //:hello_test
bazel coverage --instrument_test_targets --combined_report=lcov //:hello_test
```

Read the generated Markdown at `$(bazel info bazel-bin)/hello.md`. After the
test command, the JUnit XML is in `$(bazel info bazel-testlogs)/hello_test/test.xml`,
with `profile.json` and `coverage.lcov` in the adjacent `test.outputs/` directory.
The coverage command prints the merged LCOV report path.

Run the formatting check, lint rules, and source checker:

```sh
for mode in fmt lint check; do
  bazel build //:quality \
    "--aspects=@rules_komodo//komodo:aspects.bzl%komodo_${mode}_aspect" \
    "--output_groups=komodo_${mode}" || break
done
```

Each successful check writes a JSON report under `$(bazel info bazel-bin)`.
See [source tools and native tests](../../docs/quality-tools.md) for rule attributes.
