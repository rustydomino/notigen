# NotiGen Milestone 0 design notes

## Repository inventory

- The checkout initially contained only `NOTIGEN_SPEC.md` and `AGENTS.md`; it
  had no source, build scripts, tests, or existing notification sender.
- There were no existing commands, bundle identifiers, signing settings, or
  sender registration assumptions to preserve.
- `origin` points to `rustydomino/notigen`; the branch is `main`.

## Initial setup

- License: GPL-2.0-only, as requested.
- `.gitignore` covers macOS and Swift/Xcode generated files.
- CI is deferred until the build layout and packaging route are chosen.

## Feasibility probe

The isolated probe is a minimal `.app` with bundle ID `dev.notigen.probe` and
display name **NotiGen Probe**. It does not modify ShutUpMac. It is ad hoc
signed, with no Team ID or stable signing identity.

Build only:

```sh
sh Tools/notigen/probe/build-and-run.sh --build-only
```

Build and launch:

```sh
sh Tools/notigen/probe/build-and-run.sh
```

The build succeeds on Apple Silicon with Swift 6.4.4 and the macOS 27.3 SDK.
`codesign` verifies the bundle and reports identifier `dev.notigen.probe`.

## Manual findings so far

- Initial unsigned-bundle attempt: authorization returned `UNErrorDomain` code
  1 (“Notifications are not allowed for this application”).
- The bundle was then signed ad hoc. Authorization continued to return code 1.
- On the latest instrumented run, the authorization call returned that error,
  `add` reported success for the unique request ID, and
  `getDeliveredNotifications` contained that exact ID. No banner was visible.
- An earlier run showed a notification despite the authorization error; a
  subsequent run did not. Since the earlier probe stopped before submitting a
  request, that banner cannot be attributed to a request from that invocation.
- `security find-identity -v -p codesigning` reports zero valid identities on
  this Mac. Testing with a stable signing identity remains unresolved.

## M0 manual checkpoint update

The operator reports that **NotiGen Probe** now appears in System Settings >
Notifications under the expected app identity. After turning it on there, the
probe reproducibly generates desktop notification banners. This confirms the
local `.app` bundle can generate visible notifications when enabled in system
settings. A subsequent run reported `authorization granted`, API acceptance,
and `delivered-list contains request ...: true`; the operator confirms banners
are reproducible. This resolves the earlier authorization callback error after
the sender was enabled in System Settings.

These results show that API acceptance and presence in the sender's delivered
list do not establish visible presentation by themselves. The manual settings
toggle now provides the missing evidence: the expected sender identity appears,
and banners are reproducible when enabled. The request title includes a short
unique ID that can be compared with the full ID printed by the probe.

## M1/M2 implementation decisions and findings

- The M1 worker is a real `.app` bundle with bundle ID
  `dev.notigen.sender.default`. The CLI exchanges JSON request/result files with
  it through `open -n -W`; each invocation returns explicit API status.
- M2 reuses that worker once per notification. The batch manifest records API
  submission timestamps, monotonic run offsets, callback duration, request/thread
  IDs, item results, counts, and interruption/partial status.
- This simple worker lifecycle adds measurable launch overhead. On the operator's
  M2 runs after interval pacing was corrected, median API submission gaps were
  273 ms for requested 100 ms with 20 items, 175 ms for 0 ms with 20 items,
  252 ms for 100 ms with 50 items, and 134 ms for 0 ms with 50 items. Use the
  manifest's actual timings when comparing workloads; a future worker protocol
  may reduce this startup floor if tighter pacing is required.
- The operator confirmed that setting the sender to Desktop + Persistent and
  grouping Off produces individual desktop notifications. Default transient
  notifications remain available in Notification Center after disappearing.
- Ad hoc signing works after the sender is enabled in System Settings, but
  authorization requests returned a denial instead of a prompt on this Mac, and
  the machine has no valid code-signing identity. Stable permissions across
  rebuilds and release signing remain open packaging concerns.

## M6 local package

- `package.sh` builds a relocatable ZIP containing one `NotiGen.app` bundle.
  The CLI is in `Contents/MacOS`; the three sender app bundles are in
  `Contents/Helpers`. `notigen` resolves symlinks before looking for those
  bundles, so a user-level command symlink works.
- Sender app bundles carry version `0.1.0` and build `1`, matching the current
  CLI version. The package remains ad-hoc signed for local testing.
- `security find-identity -v -p codesigning` reports zero valid identities on
  this Mac. The intended public distribution is source code plus build
  instructions, so a Developer ID account is not a release prerequisite. If
  prebuilt binaries are offered later, Developer ID signing, notarization, and
  Gatekeeper validation would need separate planning.

The detailed M1 and M2 operator record is in `Tools/notigen/MANUAL_TESTING.md`.
