# NotiGen

NotiGen is a Swift CLI for generating local macOS notifications and repeatable
notification workloads for manual testing. Its synthetic sender apps are
selected with `fakeapp`, `fakemail`, and `fakechat`; they run as NotiGen-branded
test apps rather than real desktop, mail, or chat apps.

## Build

```sh
sh Tools/notigen/build.sh
```

The CLI is `Tools/notigen/build/notigen`. The build creates three independent
synthetic sender apps: NotiGen Default, NotiGen Mail, and NotiGen Chat, each
with a distinct app icon.

Create a movable local testing package:

```sh
sh Tools/notigen/package.sh
```

This writes `Tools/notigen/build/NotiGen-0.1.0-macos.zip`, containing one
`NotiGen.app` bundle. The CLI is inside `Contents/MacOS`; the three separate
sender apps are nested in `Contents/Helpers`. Finder presents the whole bundle
as one item. It is ad-hoc signed for local testing. Installing it for your own
account can be done without administrator permissions:

```sh
mkdir -p "$HOME/Applications" "$HOME/.local/bin"
ditto "/path/to/NotiGen.app" "$HOME/Applications/NotiGen.app"
ln -sfn "$HOME/Applications/NotiGen.app/Contents/MacOS/notigen" \
  "$HOME/.local/bin/notigen"
```

Add `$HOME/.local/bin` to your `PATH` if it is not already there. Then run
`notigen status` or `notigen --help`. Moving or removing `NotiGen.app` moves or
removes the CLI and all three sender apps together.

The intended public distribution is source code, so people can build NotiGen
themselves without the project maintaining a paid Apple Developer account.
This ZIP is for local testing. If prebuilt binaries are ever offered, they would
need a separate signing and Gatekeeper plan; that is not required for publishing
the source.

Check sender identities and authorization:

```sh
Tools/notigen/build/notigen status
```

Send one notification or a controlled batch:

```sh
Tools/notigen/build/notigen send --title "Test" --body "Hello" --id example-001
Tools/notigen/build/notigen batch --count 20 --interval-ms 100 \
  --sender fakeapp --grouping unique --prefix "Dismissal test"
Tools/notigen/build/notigen batch --count 12 --interval-ms 100 \
  --senders fakeapp,fakemail,fakechat --grouping unique --prefix "Mixed sender test"
Tools/notigen/build/notigen templates
Tools/notigen/build/notigen run Tools/notigen/Scenarios/m4-mixed-unique.json
Tools/notigen/build/notigen list --run <run-id>
Tools/notigen/build/notigen clear --run <run-id>
```

For `--sender`, use `fakeapp`, `fakemail`, or `fakechat`. These are synthetic
NotiGen test senders, not real desktop, mail, or chat apps.

Notification titles and subtitles are limited to 128 characters each; bodies
are limited to 1,024 characters. NotiGen removes terminal control and text
direction controls from notification text. Line breaks and tabs become spaces.
The same limits and cleanup apply to direct sends, batches, and scenario
templates. `list` sanitizes stored notification text before displaying it.
Custom notification IDs reject terminal and text-direction controls. When paths,
IDs from older notifications, or error details are echoed to a terminal,
controls are shown as visible escapes; JSON output preserves their values using
JSON escapes.

Batch runs write a JSON manifest named `notigen-run-<run-id>.json` in the
current directory. Use `--output PATH` to choose another new path. Counts over
100 need `--force`; the hard limit is 1000.
NotiGen rejects an existing output path before sending notifications. It holds
a sidecar OS lock for that path while the batch runs; if a different process
creates the output path during the batch, publication fails rather than
replacing that file. The lock is released automatically if NotiGen exits or
crashes, and its small sidecar file can be reused later.

`run` reads strict schema-versioned JSON. Scenario templates support `{index}`,
`{index:03}`, `{count}`, `{count:03}`, `{run_id}`, and `{sender}`. A saved
example is in [Tools/notigen/Scenarios/m4-mixed-unique.json](Tools/notigen/Scenarios/m4-mixed-unique.json).
Scenario files are limited to 1 MiB; NotiGen enforces the limit while reading
and again in the scenario parser.
Run `notigen templates` to write commented sample configurations to
`SCENARIO.json.templates` in the current directory. The generated file is not
valid JSON; copy one configuration and remove its comments before using it with
`notigen run`.
Each run writes a manifest with its run ID. `list --run` reports retained
delivered and pending requests belonging to NotiGen senders; it does not change
them. `clear --run` requests removal of only that run's matching notifications.
`clear --sender SENDER --all` explicitly requests removal of all delivered and
pending requests belonging to that one NotiGen sender. These operations use
each sender app's UserNotifications access and cannot clear other applications'
notifications. Removal is an OS request and does not guarantee an already shown
desktop card disappears instantly.

`list` prints totals by state and sender before listing items in stable sender
and identifier order. With `--json`, the report includes an overall `summary`,
per-sender counts, sender display names, the item array, and any sender errors.
The `run` text summary includes the scenario name, senders, grouping, interval,
duration, accepted count, and manifest path; JSON mode prints the complete
manifest.

## Current scope

Milestones 0–4 provide single notifications, controlled batches, three
synthetic sender identities with deterministic round-robin routing, saved
scenarios, read-only listing, and sender-scoped cleanup. See
[NOTIGEN_SPEC.md](NOTIGEN_SPEC.md) for the roadmap and
[Tools/notigen/MANUAL_TESTING.md](Tools/notigen/MANUAL_TESTING.md) for build,
automated checks, CLI details, and recorded manual results.

macOS controls whether an accepted request appears as a desktop notification.
For persistent desktop items, set each sender to Desktop and Persistent in
System Settings > Notifications; set grouping Off for separate items. The local
senders are ad hoc signed, so authorization may need to be enabled manually and
can reset after a rebuild. Manifests report API acceptance and timing, not
human-observed visibility. Mixed batches include the sender name in each
notification subtitle for clear identification. The operator later confirmed
that the three custom sender icons display distinctly in Notification Center.

`status` reports each sender's identity, authorization, alert permission/style,
and Notification Center setting without requesting permission. On a sender's
first `send`, NotiGen requests permission if macOS reports `notDetermined`; if
authorization was previously denied, enable that sender in System Settings >
Notifications. `status` exits with code 4 if it cannot query any sender; a
reported `denied` permission state still exits successfully.

Development instructions are in [AGENTS.md](AGENTS.md).

## License

NotiGen is licensed under the GNU General Public License, version 2 only
(SPDX: `GPL-2.0-only`). See [LICENSE](LICENSE).
