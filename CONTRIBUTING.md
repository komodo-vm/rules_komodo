# Contributing

Keep public documentation focused on rule installation and build contracts.
Do not copy product architecture, private endpoints, release manifests, or
credentials from related repositories. Use synthetic fixtures in tests.

Run `tools/check.sh` with Bazelisk, Python 3, buildifier, OpenSSL, and a JDK on
PATH. CI tests Bazel 8 and 9. Changes to downloads must cover checksum failures
and authentication; changes to actions must cover declared inputs and execution
platform selection. JVM changes must preserve transitive Java providers.

## GitHub releases

Release Please maintains a release PR from Conventional Commits on `main`.
Review its version and changelog, wait for CI, then merge it. The workflow
creates the version tag and GitHub Release. GitHub provides the ruleset source
archive, and the tag triggers the licensed Komodo test matrix. The ruleset
version tracks the Bazel module independently of the pinned Komodo runtime.

Before merging the release PR:

- Run the checks on both supported Bazel majors.
- Run `tests/release_test.sh` with a licensed Cloud session or set `KOMODO_RELEASE_ARCHIVE` to the absolute path of the pinned archive. The tag and manual release-test workflow uses the organization’s `ELIDE_STUDIO_PRIVATE_KEY` Actions secret to mint a short-lived token with read access to the distributor’s release repository. This exercises documentation, formatting, lint, checking, JUnit, profiling and LCOV through the hello sample.
- Verify a real authorized distribution, including JVM compilation with the
  declared JDK and integration with the selected native-image consumer.
- Review every tracked file for private product information or credentials.

After publication, download the tagged source archive, compute its SHA-256
integrity value, and update the README installation example. Verify the example
from a separate consumer workspace and check both tag test jobs.

The Apache-2.0 license applies to this rules package only. Downloaded software
retains its own license and access requirements.
