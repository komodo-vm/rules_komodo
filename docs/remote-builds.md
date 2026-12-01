# Remote builds and caches

Download authorization belongs on the machine running the Bazel client.
Execution and cache services use their own credentials and access controls.

| Deployment | Where Cloud credentials belong | Worker behavior |
| --- | --- | --- |
| Developer Bazel with RBE | Developer's private helper state | Receives declared Komodo distribution and JDK inputs through the execution CAS. |
| Developer Bazel with remote build caching (RBC) | Developer's private helper state | Cache returns action results; local actions use the downloaded toolchain. |
| Remotely hosted Bazel / CI | Private state or secret mount on the Bazel-client host | Action workers still receive only declared inputs. |

## Remote execution

Register the Komodo distribution matching the execution platform, including
compatible libc and runtime libraries. A macOS client can select a Linux
toolchain for Linux workers. The rules include companion distribution files and
the declared JDK as action inputs. Workers must not fetch Komodo themselves,
invoke the credential helper, or receive a developer's home directory or session.
This follows Bazel's [remote execution requirements](https://bazel.build/remote/rules).

Configure authentication for the RBE service separately, scoped to that service's
host. A Komodo artifact ticket does not authorize remote execution, cache access,
or build-event uploads. Do not use a global helper scope or forward the Cloud
Authorization header as a remote execution header.

## Remote build caching

Repository downloads and the remote action cache are separate caches. Bazel can
reuse a pinned archive locally without obtaining a new ticket. Remote action-cache
hits can reuse outputs without executing the compiler. Ticket expiry therefore
does not enforce a per-build license check or remove previously cached bytes.

Keep both cache reads and writes restricted to the licensed organization. RBE
uploads tools into its CAS, so its operators and readers may have access to the
Komodo binaries. Use tenant-isolated workers and CAS authorization, not merely a
different cache-key prefix or instance name. Remote-cache outputs and action logs
also need access controls. See [Bazel remote caching](https://bazel.build/remote/caching).

Credentials must stay out of action inputs, arguments, environment variables,
execution properties, and cache keys. Ticket rotation must not invalidate build
outputs. Grant cache write access only to trusted builders.

## CI and remotely hosted Bazel

The current helper supports browser device activation and a private rotating
Cloud session. For an initial dedicated runner, activate it for an authorized
user and persist its helper state in a private volume on the Bazel-client host.
Use a separate activation per independent host; copying a rotating refresh token
to multiple hosts creates rotation races that local file locks cannot prevent.
Do not bake the state into container images or upload it in job artifacts.

Ephemeral CI needs a Cloud machine-identity exchange tied to an organization and
Komodo entitlement. Prefer job workload identity (OIDC) over a developer's refresh
token. This is a required future Cloud capability, not something the current
browser helper implements. Issued artifact tickets may be supplied by a trusted
credential broker, but should remain restricted to the authorized Bazel-client
job and artifact. Never make interactive login part of a build action.

## Acceptance checks

Before claiming a remote deployment is verified, run a cold-cache build with a
real distribution, inspect action inputs for absent credentials, run with worker
network access disabled, and confirm a second build hits the remote cache. Renew
the ticket and confirm action keys remain unchanged. Test cross-organization
cache denial, expiry, new-ticket denial after revocation, and separate runner
sessions. Current fixture tests cover local action isolation and ticket caching;
they do not certify a particular RBE or RBC service.
