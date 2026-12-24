# NotiGen: macOS Notification Test Generator

**Status:** Implementation specification / proposed roadmap  
**Date:** 2026-12-22  
**Primary consumer:** ShutUpMac development and regression testing  
**Target OS:** macOS 27, with compatibility checks on other supported macOS releases  
**Implementation language:** Swift; prefer Apple frameworks and no third-party runtime dependencies

> **Instructions for Codex:** Work through the milestones IN ORDER. Implement only the
> current milestone, run the narrowest relevant automated checks, document what you
> changed, and STOP for a human manual-test checkpoint. Do not silently continue to
> the next milestone. A failed or inconclusive manual checkpoint is a reason to fix
> or investigate the current milestone, not to skip it. Do not modify ShutUpMac's
> dismissal engine as part of the NotiGen implementation.

## 1. Purpose and motivation

NotiGen is a standalone, CLI-first developer utility distributed alongside
ShutUpMac. It produces configurable local macOS notifications and repeatable
notification workloads. The immediate use case is measuring ShutUpMac's dismissal
behavior on different machines: a Mac Studio appears to clear notifications much
faster than MacBook Air and MacBook Pro systems, where dismissals can proceed
visibly one by one. The goal is to generate equivalent test inputs, not to
prejudge the cause of that difference.

NotiGen must also be useful on its own for manual testing of macOS notification
presentation, grouping, replacement, source identities, and lifecycle.

**Product boundaries:**

- NotiGen **generates and manages its own test notifications**.
- ShutUpMac **observes and dismisses notifications**, and owns measurements of its
  own Accessibility/dismissal operations.
- Neither executable should require the other to run.
- A future combined benchmark may correlate NotiGen workload manifests with
  ShutUpMac diagnostic logs, but the two should not share implementation code or
  silently couple their lifecycles.

## 2. Success criteria

A developer can:

1. Send a notification with chosen title, subtitle, body, and supported metadata.
2. Produce N individually identifiable notifications, in a controlled sequence or
   burst, with reliable, testable request IDs and grouping modes.
3. Generate the same workload on different Macs using a saved JSON scenario.
4. Send notifications using different, explicitly named **synthetic sender apps**.
5. Check notification permission and sender setup without guesswork.
6. Inspect **NotiGen-owned** pending/delivered notifications and clean them up.
7. Save a machine-readable run manifest showing submitted/accepted/error counts,
   identifiers, timestamps, platform details, and sender IDs.
8. Follow a repeatable, documented **manual test** to compare ShutUpMac clearing
   on different machines.

**Critical distinction:** Apple's notification API accepts requests; macOS controls
presentation. A successful request is NOT proof a distinct visible banner or
Notification Center item appeared. The tool must not overclaim delivery, visibility,
non-stacking, or dismissal success.

## 3. Constraints and decisions

### 3.1 Supported APIs and app identity

- Use `UserNotifications` (`UNUserNotificationCenter`,
  `UNMutableNotificationContent`, `UNNotificationRequest`) for notification
  generation and for querying/removing notifications owned by each sender app.
- Prefer actual, registered `.app` sender bundles with distinct, persistent bundle
  identifiers. A shell executable's claimed name is not an arbitrary notification
  source identity.
- Do **not** spoof genuine application bundle identifiers, patch the notification
  database, rely on private Notification Center APIs, or modify TCC permissions.
- Sender names must clearly indicate testing (e.g., `NotiGen Mail`, not `Mail`).
- No Accessibility permission should be required by NotiGen itself. ShutUpMac may
  separately require it.
- Notification authorization is requested per sender; provide explicit setup and
  status checks. Never assume granting one sender authorizes the rest.
- Verify worker lifecycle and process/app identity experimentally before deciding
  on a long-term CLI-to-sender IPC mechanism. Keep the first implementation simple
  and robust rather than building an unnecessary daemon.

### 3.2 Distinctness versus grouping

These are different controls:

- **Request ID:** `UNNotificationRequest.identifier`. Distinct IDs avoid the
  intentional replacement behavior of using the same request ID.
- **Thread ID:** `UNMutableNotificationContent.threadIdentifier`. Shared thread
  IDs encourage grouping; distinct or empty IDs do not guarantee independent
  presentation.
- **User presentation settings:** In System Settings > Notifications, set each
  NotiGen sender's **Notification grouping = Off** when testing non-stacked items.
  Use **Alerts** when persistent notifications are useful; macOS controls this
  setting. Also account for Focus, notification permission, and foreground state.
- A ``nonstacked`` preset should mean **unique request IDs + unique thread IDs**,
  and a setup check/instruction to set OS notification grouping Off. It must NOT
  claim to programmatically disable all grouping.

### 3.3 Delivery, measurement, and safe defaults

- Separate **request submitted**, **request accepted by API**, **observed delivered
  in sender's Notification Center list**, **visually confirmed**, and **dismissed
  by ShutUpMac**. They are different states with different evidence.
- `getDeliveredNotifications` reports notifications belonging to the calling app
  still retained in Notification Center; it does not give global AX visibility or
  full delivery/dismissal timing of unrelated apps.
- Use monotonic time for measured intervals/durations, and wall-clock UTC
  timestamps for cross-tool correlation. Document clock limitations across Macs.
- Batch default: 10 notifications, 100 ms interval, no sound, synthetic fakeapp
  sender; cap a normal run at 100, requiring `--force` above that (hard limit 1000).
  Validate and clearly report limits. Avoid unbounded floods.
- Do not silently delete non-NotiGen notifications. `clear` acts only on NotiGen
  sender identities, and `--all` requires explicit user intent.
- No background monitor or always-running daemon in v1.0.

## 4. User-facing command contract (target interface)

Names and options below are the **intended stable UX**, subject to findings from
Milestone 0. Preserve an existing useful NotiGen flag where practical; when
breaking an old interface, document migration rather than silently dropping it.

```sh
# Inspect sender identity and current permission state
notigen status

# One arbitrary notification from a synthetic NotiGen sender
notigen send --sender fakeapp --title "Test" \
  --subtitle "Subtitle" --body "Arbitrary body" \
  --id example-001 --thread experiment-a

# Reproducible, individually identifiable batch
notigen batch --count 50 --interval-ms 100 \
  --sender fakeapp --grouping unique --prefix "Dismissal test"

# Fast delivery request burst (not a guarantee of simultaneous display)
notigen batch --count 50 --interval-ms 0 --grouping unique

# Replacement / stacking controls
notigen batch --count 10 --grouping shared --thread test-stack
notigen send --id replacement-001 --title "Before"
notigen send --id replacement-001 --title "After"

# Multiple synthetic sources
notigen batch --count 30 --senders fakeapp,fakemail,fakechat --grouping unique

# Saved workload and machine-readable status
notigen run tests/workloads/dismissal-stress.json --output run.json
notigen list --sender fakeapp --json
notigen list --run <run-id> --json
notigen clear --run <run-id>
notigen clear --sender fakeapp --all
```

**Global CLI behavior**

- Support `--help`, `--version`, and `--json` where output is structured.
- Use the public sender names `fakeapp`, `fakemail`, and `fakechat` for `SENDER`
  arguments; keep the underlying bundle identifiers stable.
- Normal informational output goes to stdout; errors/progress go to stderr;
  `--json` stdout must be parseable without surrounding progress text.
- Stable, documented exit codes: 0 success; 2 invalid usage; nonzero distinct
  codes for denied permission, unavailable sender/OS capability, partial batch
  failure, and internal errors (exact numeric mapping documented in implementation).
- Strict, helpful validation: count > 0, interval >= 0, valid sender, safe field
  lengths, supported grouping, permitted output path, sensible timeouts.
- Support Unicode notification content and shell-quoted text without accidental
  reinterpretation.
- No shell interpolation or untrusted script execution in workload files.

### 4.1 Content parameters

**Required in v1:** `--title`, `--subtitle`, `--body`, `--id`, `--thread`,
`--sender`, and optional `--sound default|none` (default `none`). Titles/subtitles/
bodies may be empty; at least one user-visible content field should be present
unless a deliberate test flag allows an empty notification.

**Optional after the core milestones:** category/action configuration, supported
interruption levels, attachments, and more advanced delivery triggers. Avoid
claiming support for privileged/entitlement-dependent interruption types.

### 4.2 Batch semantics

- Each batch receives a unique `run_id`; each generated request gets a stable
  `notigen.<run_id>.<sequence>` identifier unless intentionally testing replacement.
- `--prefix` generates readable titles such as `Dismissal test 001/050`.
- `--interval-ms 0` means submit sequential requests as quickly as the API
  permits; it does **not** promise simultaneous macOS visual delivery.
- `--grouping unique`: distinct thread ID per notification (benchmark default).
- `--grouping shared`: a single shared thread ID (stack/clear-all testing).
- `--grouping none`: leave thread ID empty (system may still group by app).
- Stable deterministic sender distribution for multi-sender batches, e.g.,
  round-robin by index, with that decision recorded in the manifest.
- Batch failures must be itemized. An interruption/cancellation must preserve
  the partial run manifest and return a nonzero status.

### 4.3 Scenario format (v1)

Use versioned JSON with explicit defaults; reject unknown schema versions and
invalid values with actionable errors. Example:

```json
{
  "schema_version": 1,
  "name": "dismissal-stress",
  "count": 50,
  "interval_ms": 100,
  "senders": ["fakeapp"],
  "grouping": "unique",
  "title_template": "Dismissal test {index:03}/{count:03}",
  "subtitle_template": "NotiGen",
  "body_template": "Run {run_id}, item {index}"
}
```

Define whether indices begin at 1 (**recommended: yes**). Implement a small,
documented substitution vocabulary; reject unsupported placeholders rather than
silently outputting incorrect text. Do not add a general templating language.

## 5. Implementation organization

Suggested logical modules (actual file layout should follow repository conventions
and the existing implementation):

```text
Tools/notigen/                     # proposed; adapt to actual repo
  Sources/
    NotiGenCLI/                   # argument parsing, stdout/stderr, exit codes
    NotiGenCore/                  # payloads, plans, validation, JSON, manifests
    NotiGenSender/                # code shared by synthetic sender bundles
  Tests/                           # unit tests, no GUI or permission needed
  Resources/                       # Info.plist templates, sender icons
  Workloads/                       # benchmark and grouping example scenarios
  README.md
  MANUAL_TESTING.md
```

The CLI orchestrates. A sender app is responsible for authorization, submitting
requests, inspecting its own notifications, and deleting its own notifications.
Keep a clear boundary for operations directed at each sender. The worker must
report explicit success/error results to the CLI; a fire-and-forget `open` call
alone is insufficient to prove a request was accepted.

**Packaging choice is a milestone deliverable:** compare an existing NotiGen
approach with a minimal bundled worker and select the simplest reliable route.
Bundle registration, stable signing identity across rebuilds, and first-launch
permissions matter more than sophisticated IPC.

## 6. Milestone plan with STOP / manual acceptance gates

### Milestone 0 - Repository inventory and macOS 27 feasibility spike

**Implement:** No feature rewrite yet. Inspect the real repository, existing
NotiGen source/build scripts, `README.md`, `TESTING.md`, `TODO.md`, licensing, and
any current test-notification sender. Record what can be reused, current commands,
bundle IDs, signing/registration assumptions, and any macOS 27 breakages. Make a
minimal probe only if needed to validate `.app` identity and notification delivery
from the command line. Write `Tools/notigen/DESIGN_NOTES.md` or an equivalent.

**Automated checks:** Existing NotiGen build/tests, or compile the isolated
feasibility probe; do not modify ShutUpMac behavior.

**Manual checkpoint M0:**

- [ ] One existing/probe notification is submitted from the target Mac.
- [ ] It appears under the expected app identity in System Settings > Notifications
      (if notification display is allowed).
- [ ] Note authorization/presentation results on macOS 27.
- [ ] Identify which existing NotiGen interfaces should remain compatible.

**Gate:** Present design and findings; STOP for approval before structural work.

### Milestone 1 - Minimal reliable single-sender CLI

**Implement:** Stable `notigen send`, sender status listing, `--help`, `--version`,
reliable sender worker, authorization flow, exit/error reporting. Support title, subtitle,
body, unique/custom request ID, optional thread, sound on/off. Make
`status` show each sender's bundle identity, authorization state, alert
permission/style, and Notification Center setting. A sender's first `send`
requests authorization when the status is `notDetermined`. Document installation
and how to set Alerts.

**Automated checks:** Argument validation; empty/Unicode content; IDs and threads;
serialization; error mapping; deterministic output; malformed CLI invocations.

**Manual checkpoint M1:**

- [ ] First-run permission is requested appropriately; refusal yields a clear error.
- [ ] A notification displays the intended title/subtitle/body and sender name.
- [ ] Two unique IDs create two notifications (if OS presentation permits).
- [ ] Reusing an ID exhibits replacement behavior as observed, or a documented
      platform limitation is recorded.
- [ ] A subsequent invocation works after the first helper process has exited.

**Gate:** Stable one-notification workflow; STOP.

### Milestone 2 - Controlled single-sender batches and non-stacking verification

**Implement:** `batch --count`, `--interval-ms`, `--prefix`, grouping modes,
run IDs, unique request IDs, basic manifest, safety caps, partial-error reporting.
Do not add multi-sender IPC complexity yet. Support simple rate-limited delivery
and zero-interval submission.

**Automated checks:** Unique IDs/thread IDs; count; ordering; prefix formatting;
zero/nonzero intervals; partial failure; cap and `--force`; interrupt handling;
manifest schema; monotonic interval bookkeeping.

**Manual checkpoint M2 - crucial for dismissal testing:**

- [ ] Disable ShutUpMac auto-dismiss and relevant rules temporarily.
- [ ] In System Settings > Notifications > NotiGen sender, set **Notification
      grouping = Off** and preferably **Alerts**. Disable Focus or allow the test
      sender; record settings and session state.
- [ ] Generate 5 notifications with unique thread IDs; visually confirm five
      independently dismissible items, **not one collapsed stack**.
- [ ] Repeat with 20 and, if stable, 50; note any OS presentation limits.
- [ ] Generate a deliberately shared-thread batch and observe the difference.
- [ ] Repeat a 20-item run with the same parameters; confirm generated titles,
      IDs, and counts are reproducible except for intentional run IDs/timestamps.
- [ ] Test `--interval-ms 0` and 100 and record accepted versus actually visible
      counts, not merely the API-returned count.

**Gate:** If 20/50 unique notifications are not individually visible, investigate
macOS presentation/registration/grouping before claiming a usable stress test.
Record any workaround as a manual prerequisite. STOP.

### Milestone 3 - Multiple synthetic application identities

**Implement:** Ship at least three persistent, clearly named sender bundles:
`fakeapp`, `fakemail`, and `fakechat` (e.g., NotiGen Default/Mail/Chat). Each has its own
bundle identifier and icon where practical. Add `status`, `--senders`, and
deterministic round-robin routing. Reuse shared worker code. The first `send`
for a sender requests authorization when needed.
Do not implement arbitrary sender creation or impersonation of installed apps.

**Automated checks:** Registry validation; bundle ID uniqueness; routing order;
unknown/unavailable sender errors; no cross-sender ID collision; per-sender
operation results; mixed failure behavior.

**Manual checkpoint M3:**

- [ ] Verify three distinct senders appear in notification settings.
- [ ] Verify permissions are independent and clearly diagnosed.
- [ ] Generate a 12-item mixed batch, and confirm sender names/icons are correct.
- [ ] With grouping Off per sender, confirm individual items remain independent.
- [ ] Rebuild/reinstall and verify app identity/permissions are reasonably stable.

**Gate:** Mixed-source test is repeatable; STOP.

### Milestone 4 - Scenario files, inspection, and scoped cleanup — completed

**Implement:** `run <scenario.json>`, versioned schema, `list --sender` and
`list --run`, `clear --run`, and explicitly scoped `clear --sender ... --all`.
Have each worker query/remove only its own notifications. Handle both delivered
and pending requests as distinct categories; document what `clear` removes.
Persist manifests outside the app bundle in a user-writable output directory,
with user-selected `--output` where specified. Never remove unrelated app items.

**Automated checks:** JSON schema rejection; template expansion; run mapping;
read-only list behavior; cleanup scope; malformed/missing manifest; idempotent
clear; partial cleanup failure; filesystem and JSON encoding errors.

**Manual checkpoint M4:**

- [ ] Execute the same saved scenario twice, producing two distinct run IDs.
- [ ] `list` can show owned delivered/pending items without changing them.
- [ ] Clearing the first run leaves the second run's items untouched.
- [ ] Clearing a `fakemail` sender run leaves `fakechat` and real applications untouched.
- [ ] Interrupted/failed scenario yields a usable partial manifest.
- [ ] An intentionally dismissed notification is correctly absent from subsequent
      delivered-list results; no false promise of complete UI visibility.

**Gate:** No destructive cross-run or cross-app effects; STOP.

**M4 result:** Implemented the v1 scenario runner, manifests, read-only listing,
and sender-scoped cleanup. The 19-test Swift suite and CLI smoke checks passed.
The operator completed the manual checkpoint and reported that the workflow
worked as expected. See `Tools/notigen/MANUAL_TESTING.md` for commands and the
recorded result.

### Milestone 5 - ShutUpMac dismissal benchmark protocol

**Implement:** Add sample workload files and a benchmark guide, not changes to
ShutUpMac's core engine. Manifests should include the workload parameters, actual
API-submission times, sender IDs, counts, status/error detail, OS version, hardware
model/architecture (non-sensitive), and a place for an operator-entered result.
Optionally add a CLI-generated report template; do not falsely infer AX dismissal
latency from NotiGen's delivered-list polling.

**Automated checks:** Manifest completeness, consistent JSON schema, stable
scenario interpretation, and missing/error data handling.

**Manual checkpoint M5 - run on EACH Mac:**

- [ ] Record Mac model, OS version/build, notification settings, Focus state,
      ShutUpMac version/commit, relevant auto-dismiss/rule settings.
- [ ] With ShutUpMac auto-dismiss OFF, clear old NotiGen test items and generate
      a 20-item unique-thread single-sender workload.
- [ ] Confirm expected independent items visually; note visible count.
- [ ] Trigger `shutupmac-cli --clear-desktop --debug` and collect stdout/stderr.
- [ ] Repeat with 50 items only if 20 items are reliable; conduct at least three
      runs under similar conditions, cleaning/resetting between runs.
- [ ] Test `--clear-all` separately. Do not compare `--clear-all` times directly
      to per-item desktop clearing, because these may use different UI paths.
- [ ] Run a separate shared-thread/stack workload; do not mix grouped and
      ungrouped timing results.
- [ ] Capture human-observed elapsed time, number remaining, visible one-by-one
      behavior, and any anomalies. Screen recording is optional.
- [ ] Compare Mac Studio, MacBook Air, and MacBook Pro outcomes **without claiming
      CPU speed is the cause**. Identify whether further ShutUpMac instrumentation
      is needed to distinguish AX call time, UI update time, and polling waits.

**Gate:** Benchmarks are reproducible enough to guide a separate ShutUpMac
optimization task; STOP. No unreviewed optimization changes in this milestone.

### Milestone 6 - Packaging, documentation, and release readiness

**Implement:** Make NotiGen easy to build/install from the ShutUpMac repository,
include helper bundles and assets, document permissions, usage, troubleshooting,
macOS 27 known behavior, and workload examples. Keep distribution independent of
ShutUpMac's normal end-user app startup. Align version/build metadata and signing
strategy with repository conventions; avoid brittle paths and permission resets.
For final deployment packaging, aim to expose a single `notigen` command to the
user while nesting the three sender app bundles inside the NotiGen package. Keep
their separate bundle identifiers so macOS continues to treat them as distinct
notification senders. The first package format is a relocatable ZIP for local
testing, containing one `NotiGen.app` bundle with the CLI in `Contents/MacOS`
and sender bundles in `Contents/Helpers`.
The intended public distribution is source code with build instructions; a
paid Developer ID account and notarization are not required for that path. If
prebuilt binaries are considered later, signing and Gatekeeper validation need
a separate release decision.

**Automated checks:** Clean builds, CLI/unit tests, packaging paths,
reproducible bundle IDs, help text, example scenarios, and repository's existing
relevant regression suite. Use appropriate Apple Silicon/Intel build validation
where supported by available hardware/toolchain.

**Manual checkpoint M6:**

- [ ] Test from a clean checkout / fresh install path in an interactive session.
- [ ] Confirm `notigen status`, a single notification, a 20-item batch,
      multi-sender operation, scenario replay, and scoped cleanup.
- [ ] Verify removing NotiGen does not remove or modify ShutUpMac or Notilog data.
- [ ] Verify ShutUpMac still builds/works as before, including its existing test
      notification action and both CLI tools.
- [ ] Review docs and examples against exact released command syntax.

**Gate:** Candidate v1.0 ready for separate maintainer release decision.

## 7. Manual test result template

Maintain a `MANUAL_TESTING.md` check-in log (or one file per run) with at least:

```text
Milestone: M2 / M3 / M4 / M5
Date/time + timezone:
Mac model, chip, memory:
macOS version + build:
NotiGen commit / build / sender IDs:
ShutUpMac commit / build (if relevant):
Notification permission / Alerts or Banners / Grouping / Focus:
Command or scenario file:
Expected API-accepted requests:
Actual accepted / rejected:
Observed distinct UI items:
Observed stacks:
Cleanup result:
ShutUpMac dismissal command / debug log (if relevant):
Observed time and remaining items (if relevant):
PASS / FAIL / INCONCLUSIVE:
Notes, screenshots, logs:
```

Keep **human-observed visual count** separate from a tool-reported delivered
count. A discrepancy is a test finding, not something to paper over.

## 8. Definition of done and guardrails

- Each milestone contains implementation, focused automated checks, user-visible
  docs, and a recorded manual-test result before advancing.
- CLI success/failure is unambiguous; unknown flags and bad input never silently
  succeed. JSON output remains valid even on partial failures where feasible.
- No hidden permanent process, private API, `sudo`, database edits, or automatic
  TCC modification is required by the standard path.
- No command described as `clear` can dismiss unrelated applications' items.
- No claim that a particular grouping mode guarantees a certain visual outcome.
- No claim that timing of request acceptance measures ShutUpMac dismissal speed.
- Do not introduce a dependency on Notilog or ShutUpMac into NotiGen.
- Follow existing repo conventions and update any conflicting docs accurately;
  report uncertainty if the repo or OS behavior diverges from this spec.
- Commit at tested, meaningful milestones only; provide exact commands/results
  and a short recap before requesting the next manual checkpoint.

## 9. Explicitly deferred (post-v1 candidates)

- Arbitrary creation of new synthetic sender bundles from the CLI.
- True impersonation of Apple or third-party application identities.
- Private API/Notification Center database injection.
- Automated AX-based verification that all notification cards are physically
  visible; if later built, keep it separate from NotiGen's public API generator.
- Automatic start/stop orchestration of ShutUpMac and Notilog.
- Direct optimization of ShutUpMac's dismissal loop.
- Heavy scenario scripting, long-running daemons, web UI, or telemetry upload.
- Privileged interruption types or undocumented presentation controls.

## 10. References and existing integration points

- ShutUpMac repository: https://github.com/rustydomino/shutupmac
- Existing manual testing checklist: https://github.com/rustydomino/shutupmac/blob/main/TESTING.md
- Existing development TODO: https://github.com/rustydomino/shutupmac/blob/main/TODO.md
- Apple UserNotifications framework: https://developer.apple.com/documentation/usernotifications
- Apple `UNUserNotificationCenter`: https://developer.apple.com/documentation/usernotifications/unusernotificationcenter
- Apple thread identifiers: https://developer.apple.com/documentation/usernotifications/unmutablenotificationcontent/threadidentifier
- Apple macOS notification settings: https://support.apple.com/guide/mac-help/change-notifications-settings-mh40583/mac

**Repository-specific note:** This specification is informed by the public
ShutUpMac README and TESTING/TODO documents, but Codex must still inspect the
current local checkout and existing NotiGen source before making changes. The
public repository describes ShutUpMac's existing test notification action,
`shutupmac-cli --clear-desktop`, `--clear-all`, and AX/debug diagnostics; those
are the benchmark integration points. Do not infer current NotiGen internals
from this spec alone.
