# Hello sample

This independent Bazel workspace compiles and runs a small program using the
rules in the checkout. It currently selects a Linux x86-64 distribution.

1. Set `JAVA_HOME` to a JDK supported by your supplied compiler (the sample was
   verified with JDK 25).
2. Copy `release.MODULE.bazel.example` to `release.local.MODULE.bazel`. Fill in
   the version and SHA-256 supplied to you separately. For a local archive or
   alternate download endpoint, set the optional `urls` entry.
3. Configure download authentication in your personal bazelrc if required. See
   [authentication](../../docs/authentication.md). Local file URLs need none.
4. Run from this directory:

   ```sh
   bazel build //:hello
   bazel run //:run
   ```

Expected output: `Hello, world!`.

With a distribution supporting the source tools and native test runner, also run
`bazel test //:hello_test`. Apply the [quality aspects](../../docs/quality-tools.md)
to `//:quality` for formatting, checking, and linting.

Release metadata and local settings are gitignored. Keep credentials outside the
workspace. The sample contains no release pin or access material. Optional
machine-specific Bazel options belong in `.bazelrc.local`; build caches should
use your normal external cache location.
