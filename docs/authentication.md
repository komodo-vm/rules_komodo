# Download authentication

Credentials are an installation concern. Do not put usernames, passwords,
licenses, signed URLs, or authentication header values in `MODULE.bazel`, BUILD
files, attributes, action arguments, or checked-in `.bazelrc` files. URLs with
user information, query strings, or fragments are rejected without echoing the
URL in the validation error. HTTPS is required; absolute `file:///` URLs are
accepted for offline artifacts and tests.

## Activate Elide Cloud downloads

From a consuming workspace with a dependency on `rules_komodo`, run:

```sh
bazel run @rules_komodo//tools:komodo-credential-helper -- install
bazel run @rules_komodo//tools:komodo-credential-helper -- login
```

Copy the line printed by `install` into your personal bazelrc. It points Bazel
to a standalone executable under `~/.local/bin`. Approve the device in your
licensed workspace when prompted by `login`. Normal builds then use that
session. Run `install` again after upgrading the ruleset to update the executable.
The helper requires Python 3.8 or newer on Linux or macOS.

The intended Cloud policy is 72-hour artifact tickets. The helper persists them
in private files under `~/.config/elide/komodo-bazel`, keyed by artifact URL,
and refreshes them automatically when needed. It honors the actual server expiry;
the client cannot extend a shorter ticket. A fresh login clears cached tickets.
Add `common --credential_helper_timeout=60s` alongside the host-scoped helper
setting. Network exchange is bounded to 45 seconds and session-lock waits to five
seconds. Credentials are never supplied to compilation actions.

An issued bearer ticket remains valid until expiry even if workspace access or
the license is subsequently revoked. New ticket issuance checks current access.
Downloaded files can remain usable from caches independently of ticket expiry.
See [remote builds and caches](remote-builds.md) for deployment boundaries.

## Netrc

Create a file outside the checkout, readable only by its owner. Populate it with
the values supplied out-of-band:

```text
machine downloads.example.invalid
  login YOUR_ASSIGNED_USERNAME
  password YOUR_ASSIGNED_PASSWORD
```

Point Bazel at its path through your environment:

```sh
chmod 600 "$HOME/.config/komodo/download.netrc"
export NETRC="$HOME/.config/komodo/download.netrc"
bazel build //path:target
```

Bazel's normal home-directory netrc discovery also works. The extension contains
no netrc-path attribute, so workstation paths need not enter module configuration.
The lower-level `komodo_repository` accepts a `netrc` path when needed.

For a license accepted in the Authorization header, put the license in the
external netrc password field, use a non-secret login value as directed by the
endpoint operator, and add `auth_patterns = {"downloads.example.invalid":
"Bearer <password>"}` to the tag. The template is public; the substituted value
is used only for fetching. Other Authorization schemes can use the same
placeholder. Match the endpoint's documented scheme.

## Credential helpers

For custom headers, token refresh, or an external secret store, use Bazel's
[credential helper interface](https://bazel.build/external/overview#authentication).
Configure the host-scoped helper in your user Bazel configuration or ignored
`.bazelrc.local`:

```text
common --credential_helper=downloads.example.invalid=/absolute/path/to/helper
```

Provision the helper and its secret source outside this repository. It receives
a JSON request on stdin and returns JSON containing HTTP headers on stdout.
Never write credential values to its logs. Bazel gives credential helpers
precedence over netrc authentication. Scope helpers to the intended host.

## CI and caches

Provision a netrc file or helper using your CI secret manager in a temporary
directory outside the checkout, restrict its permissions, and remove it after
the job. Pass paths rather than credential values on command lines. Do not enable
shell tracing around provisioning or upload credential files as CI artifacts.

These rules never copy netrc files into generated repositories or pass their
contents to build actions. Native Bazel diagnostics and third-party helpers still
need appropriate log handling, particularly for malformed credential files.

A matching repository cache entry may satisfy a download without contacting the
endpoint. Credential revocation does not revoke copies already downloaded.
Restrict access to caches and remote execution services according to the terms
of the distribution. Runtime licensing, if any, is separate from endpoint access.

The downloader uses Bazel's [netrc and auth-pattern utilities](https://bazel.build/rules/lib/repo/utils#get_auth)
and native credential helper support.
