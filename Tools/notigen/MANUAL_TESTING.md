# NotiGen manual testing

Build the CLI and bundled sender app:

```sh
sh Tools/notigen/build.sh
```

The automated package and CLI checks are:

```sh
swift test --package-path Tools/notigen
sh Tools/notigen/check-cli.sh
```

## M1: single-sender workflow

The executable is `Tools/notigen/build/notigen`. Check sender setup and
authorization:

```sh
Tools/notigen/build/notigen status
Tools/notigen/build/notigen status --json
```

For sender selections, use `fakeapp`, `fakemail`, or `fakechat`. These names
refer to NotiGen's synthetic test apps (displayed as NotiGen Default, NotiGen
Mail, and NotiGen Chat).

`status` is read-only. It reports the authorization state and the values
UserNotifications exposes for alert permission, alert style, and Notification
Center delivery. Compare those fields across senders when their System Settings
appear identical but their presentation differs. It exits with code 4 when one
or more sender apps cannot be queried; a sender with denied notification
permission is still a successful status query.

Send a notification with Unicode and a custom request ID:

```sh
Tools/notigen/build/notigen send --sender fakeapp \
  --title "NotiGen M1 test 🌱" --subtitle "Manual checkpoint" \
  --body "Confirm the title, subtitle, body, and sender name." \
  --id m1-manual-001 --thread m1-manual --sound none
```

Notification titles and subtitles are limited to 128 characters each, and
bodies to 1,024 characters. Terminal control and text direction controls are
removed from titles, subtitles, and bodies; tabs and line breaks become spaces.
The policy also applies to batch prefixes and scenario templates, and `list`
sanitizes notification text before printing it.
Scenario JSON files are capped at 1 MiB. The CLI enforces this limit while
reading the file, and the scenario parser rejects oversized in-memory input too.
Custom notification IDs reject terminal and text-direction controls. Other
control characters echoed in terminal messages, paths, and older stored IDs
are displayed as visible escapes. JSON output remains valid and preserves the
original values using JSON escapes.

Send two separate IDs, then try a replacement by reusing one ID:

```sh
Tools/notigen/build/notigen send --title "M1 unique one" --id m1-unique-001
Tools/notigen/build/notigen send --title "M1 unique two" --id m1-unique-002
Tools/notigen/build/notigen send --title "M1 replace before" --id m1-replace-001
Tools/notigen/build/notigen send --title "M1 replace after" --id m1-replace-001
```

At the checkpoint, verify:

- First-run authorization is requested when needed; denying it returns exit code 3
  with a clear instruction to enable the sender in System Settings > Notifications.
- The notification content and sender identity are correct. API acceptance alone
  does not prove a banner was visible.
- Separate IDs result in separate retained items if macOS presentation permits.
- Reusing an ID replaces the earlier request, or record the observed limitation.
- A later CLI invocation still works after the worker app exits.

### M1 manual findings

- The initial sender status check from interactive Terminal reported bundle ID
  `dev.notigen.sender.default`, macOS 27.3, and initially `notDetermined`.
- The initial authorization request did not show a prompt and reported `denied`
  with error 1 and an instruction to enable NotiGen Default in System Settings.
  After manual enablement, status reported `authorized` and
  sends worked. The sender is ad hoc signed; this Mac has no valid signing identity,
  so stable authorization across rebuilds remains unverified.
- The operator observed banners titled `M1 unique one` and `M1 unique two` on
  separate-ID sends. After reusing `m1-replace-001`, only one notification
  remained visible on the desktop, consistent with replacement.
- A screenshot of `m1-content-check` showed the expected title, subtitle, and
  body. The sender was NotiGen Default.
- The CLI and helper worked across subsequent invocations. API acceptance was
  reported for each M1 send. The first `m1-manual-001` banner itself was not
  separately recalled.

To inspect machine-readable output and usage errors:

```sh
Tools/notigen/build/notigen status --json
Tools/notigen/build/notigen send --title "JSON check" --json
Tools/notigen/build/notigen send --title
```

Record OS notification permission and presentation settings with the results.

## M2 batch manual test

Build and run focused checks:

```sh
sh Tools/notigen/build.sh
swift test --package-path Tools/notigen
sh Tools/notigen/check-cli.sh
```

Because the local sender is ad hoc signed, a rebuild may change its code
identity and reset its notification permission. Run `status` after rebuilding;
if it reports `denied` or `notDetermined`, check System Settings > Notifications
and enable NotiGen Default before the batch runs.

Check that unsafe counts are rejected without sending notifications:

```sh
Tools/notigen/build/notigen batch --count 101
Tools/notigen/build/notigen batch --count 1001 --force
```

The first count needs `--force`; the second exceeds the hard limit even with
`--force`. Normal M2 manual workloads are smaller:

```sh
Tools/notigen/build/notigen batch --count 5 --interval-ms 100 \
  --sender fakeapp --grouping unique --prefix "M2 unique"
Tools/notigen/build/notigen batch --count 5 --interval-ms 100 \
  --sender fakeapp --grouping shared --thread m2-stack --prefix "M2 shared"
Tools/notigen/build/notigen batch --count 5 --interval-ms 0 \
  --sender fakeapp --grouping unique --prefix "M2 zero interval"
Tools/notigen/build/notigen batch --count 20 --interval-ms 100 \
  --sender fakeapp --grouping unique --prefix "M2 repeat 20"
Tools/notigen/build/notigen batch --count 20 --interval-ms 0 \
  --sender fakeapp --grouping unique --prefix "M2 zero 20"
```

Each run writes `notigen-run-<run-id>.json` in the current directory. Use the
manifest to compare request IDs, thread IDs, actual API submission timestamps,
accepted counts, and itemized errors. It does not report visible banner counts.
The `--output PATH` option selects a different, not-yet-existing file path.
NotiGen rejects an existing path before sending the first notification. It holds
a sidecar OS lock for that output path during the batch, then publishes the
finished manifest with a no-overwrite operation. If another process creates the
output path during the run, NotiGen reports the collision and leaves that file
untouched; the notifications may already have been sent. The OS releases the
sidecar lock if NotiGen exits or crashes. Its small sidecar file may remain in
the system temporary directory and is reused by later runs.

Sender operations time out after 60 seconds. Sends get 120 seconds so a user
can respond to a first-run macOS permission prompt. Press Control-C to interrupt
an active sender operation. A single operation exits with code 130. An
interrupted batch writes a partial manifest and exits with code 5.

For the M2 acceptance check on macOS 27, open System Settings > Notifications >
NotiGen Default. Set Alert Style to Desktop and the notification style to
Persistent if desktop items should remain until dismissed. Set Notification
grouping to Off for unique-thread batches, and make sure Focus allows the
sender. (On earlier macOS versions, the choices may be labelled Banners and
Alerts.) With ShutUpMac auto-dismiss disabled, run a 5-item unique-thread batch and confirm
five separately dismissible items. Repeat with 20 and then 50 only if the
previous run is reliable. Compare a 5-item shared-thread batch. Run the same
20-item unique workload twice and compare titles, IDs, and counts (run IDs and
timestamps differ). Finally compare interval 0 and 100 ms. Record API-accepted
and human-observed visible counts separately.

Repeat the 20-item command with the same arguments to compare deterministic
titles and counts. To try 50 items only after 20 is reliable, change `--count 20`
to `--count 50` and keep the other options the same.

Safety caps: counts 1–100 run normally; 101–1000 require `--force`; values above
1000 are rejected. Intervals must be 0–86400000 ms. Interrupted or partially
failed runs still write a manifest and return exit code 5.

## M2 manual findings so far

The operator supplied a screenshot after the 5-item unique and shared runs. All
five unique-thread notifications appeared as separate items in Notification
Center. The shared-thread run appeared as a grouped stack. The banners did not
remain on the desktop; the notifications were retained in Notification Center.
This is a presentation finding, not a send failure. API-accepted counts and
manifest timings are recorded below; a separate human-visible count for the
larger runs was not recorded.

After the operator set NotiGen Default to Persistent desktop notifications and
turned grouping Off, they confirmed notifications appeared individually and
remained on the desktop.

The generated manifests show all requested items accepted: 5 unique, 5 shared,
two 20-item unique runs at 100 ms, two 20-item unique runs at 0 ms, and one
50-item unique run at 100 ms. Before the pacing adjustment, measured median API
submission gaps were about 300 ms for requested 100 ms intervals and about
200 ms for requested 0 ms intervals. The interval scheduler now accounts for
time spent starting and completing each worker before waiting for the next API
submission.

After the pacing adjustment, new manifests recorded 20/20 accepted at 100 ms,
20/20 at 0 ms, 50/50 at 100 ms, and 50/50 at 0 ms, all with zero item errors.
Median measured API submission gaps were respectively about 273 ms, 175 ms,
252 ms, and 134 ms. The remaining gap above requested intervals reflects the
per-item worker app launch/return time; the manifest records actual timing. The
operator reports that with Persistent desktop notifications and grouping Off,
notifications appear individually and remain on the desktop. Exact visible
item counts for the 20/50 runs were not separately reported.

## M3 mixed sender manual test

Build all three sender apps and inspect their current authorization states:

```sh
sh Tools/notigen/build.sh
Tools/notigen/build/notigen status
```

Authorization is independent per app. Enable NotiGen Default, NotiGen Mail,
and NotiGen Chat in System Settings > Notifications as needed. Then run a
12-item batch with round-robin sender routing:

```sh
Tools/notigen/build/notigen batch --count 12 --interval-ms 100 \
  --senders fakeapp,fakemail,fakechat --grouping unique --prefix "M3 mixed"
```

Verify each sender name appears in the notification subtitle, each sender's
authorization is diagnosed independently, and the manifest attributes each
item to the expected sender and bundle ID. Set grouping Off for each sender to
inspect the items individually. Rebuild and run `status` again to check
that the three app identities remain stable. The local apps are ad hoc signed;
macOS may require authorization to be enabled again after rebuilding.

To verify that shared threads do not cross sender apps, temporarily set
Notification grouping to Automatic for all three senders, clear the earlier M3
notifications, and run:

```sh
Tools/notigen/build/notigen batch --count 12 --interval-ms 100 \
  --senders fakeapp,fakemail,fakechat --grouping shared \
  --thread m3-cross-sender-stack --prefix "M3 shared thread"
```

The expected result is three sender-specific stacks with four notifications
each. A single stack containing all three sender subtitles would indicate
cross-sender grouping. Restore grouping Off afterward if that is the preferred
setting for the other M3 checks.

### M3 manual findings

The operator confirmed that the mixed batch subtitles identify NotiGen Default,
NotiGen Mail, and NotiGen Chat, and that notifications remain on the desktop
with Persistent alert style. The shared-thread run formed stacks by sender app;
the operator initially missed the stacks in the newer Notification Center
interface, then confirmed they were present. At first, notification icons looked
like the same macOS placeholder despite distinct icons in the app bundles. In a
later check, the operator confirmed the custom icons now display distinctly; the
cause of the change is unknown.

Earlier attempts to refresh Launch Services did not change the generic icons,
and no supported per-sender icon-cache reset was found. Changing a bundle ID may
create a fresh notification identity, but also resets that sender's
authorization. The icons later began displaying distinctly without a bundle ID
change.

## M4 scenarios, listing, and scoped cleanup

Build the current CLI and run the focused checks:

```sh
sh Tools/notigen/build.sh
swift test --package-path Tools/notigen
sh Tools/notigen/check-cli.sh
```

The sample scenario is `Tools/notigen/Scenarios/m4-mixed-unique.json`. Run it
twice, saving manifests to distinct paths. The CLI prints each run ID:

```sh
Tools/notigen/build/notigen run Tools/notigen/Scenarios/m4-mixed-unique.json \
  --output /tmp/notigen-m4-run-one.json
Tools/notigen/build/notigen run Tools/notigen/Scenarios/m4-mixed-unique.json \
  --output /tmp/notigen-m4-run-two.json
```

Copy the `Run ID` values from the output, then inspect both runs and the Mail
sender. Listing is read-only and reports `delivered` and `pending` separately;
pending may be zero because the current scenarios submit immediate requests.
The text output gives overall and per-sender counts before listing notifications;
`--json` includes those counts in a `summary` object and retains the item details.

```sh
Tools/notigen/build/notigen list --run RUN_ID_ONE
Tools/notigen/build/notigen list --run RUN_ID_TWO
Tools/notigen/build/notigen list --sender fakemail
```

Clear only the first run and verify the second run remains. Then clear Mail's
notifications and confirm the Default and Chat items remain. Do not use the Mail
`--all` command until the run-scoped check is complete, because it intentionally
clears all NotiGen Mail items retained by that sender.

```sh
Tools/notigen/build/notigen clear --run RUN_ID_ONE
Tools/notigen/build/notigen list --run RUN_ID_ONE
Tools/notigen/build/notigen list --run RUN_ID_TWO
Tools/notigen/build/notigen clear --sender fakemail --all
Tools/notigen/build/notigen list --sender fakemail
```

For interruption/partial-manifest behavior, run the scenario with a new output
path and press Control-C during the batch:

```sh
Tools/notigen/build/notigen run Tools/notigen/Scenarios/m4-mixed-unique.json \
  --output /tmp/notigen-m4-interrupted.json
```

Verify the manifest exists and contains submitted items/status after interruption.
Control-C should stop an active sender helper promptly; the current request may
be recorded as an item error if interruption happens while it is being sent.
Dismiss one notification manually and confirm a later `list --run` no longer
reports it. `clear` asks each owning sender app to remove its own delivered and
pending requests through UserNotifications. It does not operate on ShutUpMac's
general notification dismissal behavior or on other apps' notifications.

At this manual checkpoint, verify:

- The two saved-scenario runs print distinct IDs and produce manifests with those IDs.
- `list` reports retained items without removing them and separates their states.
- Clearing run one leaves run two visible/listed.
- Clearing NotiGen Mail leaves NotiGen Chat, Default, and real-app notifications alone.
- A dismissed item disappears from that sender's delivered-list results.
- An interrupted run leaves a usable partial manifest.

### M4 manual findings

PASS. The operator reports that the M4 scenario, listing, and scoped cleanup
workflow all worked as expected. The two scenario runs produced distinct run
IDs; run-scoped cleanup preserved the other run, and sender-scoped cleanup was
limited to the selected NotiGen sender. Exact visible counts were not recorded;
the CLI's delivered/pending list remains a report of retained API-owned items,
not a claim about every banner shown on the desktop.
The operator confirmed that a delivered notification disappears from `list`
after it is dismissed, so the command does not provide a history of past items.
The operator later found that NotiGen Mail notifications had been muted, which
explained why accepted notifications appeared in Notification Center without
desktop alerts. The `status` output showed enabled alert and Notification Center
settings for Mail but does not currently expose that mute state.

### M6 preliminary folder-package smoke test (superseded)

The operator built and extracted `NotiGen-0.1.0-macos.zip`, ran `--version` and
`status` from the extracted package, then sent a notification using the packaged
Mail sender. All three senders reported authorized, and the operator confirmed
that the test notification appeared as a desktop banner. The folder package was
then replaced with the `NotiGen.app` layout. The app-bundle package requires a
fresh manual smoke test; the broader M6 manual checkpoint remains open.

### M6 app-bundle smoke test

PASS. The operator built and extracted the app-bundle ZIP, confirmed the CLI
version and sender status, and sent a test notification through the packaged
NotiGen Mail helper. The operator confirmed that a desktop banner appeared.
The broader M6 manual checkpoint (20-item batch, multi-sender run, scenario
replay, scoped cleanup, and ShutUpMac regression checks) remains open.
