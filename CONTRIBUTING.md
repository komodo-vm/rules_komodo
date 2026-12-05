# Contributing

Keep public documentation focused on rule installation and build contracts.
Do not copy product architecture, private endpoints, release manifests, or
credentials from related repositories. Use synthetic fixtures in tests.

Run `tools/check.sh` with Bazelisk, Python 3, buildifier, OpenSSL, and a JDK on
PATH. CI tests Bazel 8 and 9. Changes to downloads must cover checksum failures
and authentication; changes to actions must cover declared inputs and execution
platform selection. JVM changes must preserve transitive Java providers.

Before publishing a release:

- Run the checks on both supported Bazel majors.
- Run `tests/release_test.sh` with a licensed Cloud session or set `KOMODO_RELEASE_ARCHIVE` to the absolute path of the pinned archive. The tag and manual release-test workflow uses the organization’s `ELIDE_STUDIO_PRIVATE_KEY` Actions secret to mint a short-lived token with read access to the distributor’s release repository. This exercises documentation, formatting, lint, checking, JUnit, profiling and LCOV through the hello sample.
- Verify a real authorized distribution, including JVM compilation with the
  declared JDK and integration with the selected native-image consumer.
- Review every tracked file for private product information or credentials.
- Confirm version, source archive checksum, license, and release notes before
  adding registry metadata. No registry listing or download URL is assumed here.

The Apache-2.0 license applies to this rules package only. Downloaded software
retains its own license and access requirements.
