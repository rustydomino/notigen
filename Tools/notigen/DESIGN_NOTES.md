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

## Open M0 decisions

The app-bundle worker is a viable local probe shape and visible delivery is
confirmed after enabling the sender in System Settings. The authorization API
error and stable signing behavior remain open. Packaging and release signing
still need a decision before structural work.
