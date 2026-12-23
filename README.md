# NotiGen

NotiGen is a Swift CLI for generating local macOS notifications and repeatable
notification workloads for manual testing. It uses a bundled, synthetic sender
app named **NotiGen Default** (`dev.notigen.sender.default`).

## Build

```sh
sh Tools/notigen/build.sh
```

The CLI is `Tools/notigen/build/notigen`. The build creates three independent
synthetic sender apps: NotiGen Default, NotiGen Mail, and NotiGen Chat, each
with a distinct app icon.

Check sender identities and authorization:

```sh
Tools/notigen/build/notigen sender list
Tools/notigen/build/notigen doctor
Tools/notigen/build/notigen sender authorize --sender default
```

Send one notification or a controlled batch:

```sh
Tools/notigen/build/notigen send --title "Test" --body "Hello" --id example-001
Tools/notigen/build/notigen batch --count 20 --interval-ms 100 \
  --sender default --grouping unique --prefix "Dismissal test"
Tools/notigen/build/notigen batch --count 12 --interval-ms 100 \
  --senders default,mail,chat --grouping unique --prefix "Mixed sender test"
```

Batch runs write a JSON manifest named `notigen-run-<run-id>.json` in the
current directory. Use `--output PATH` to choose another new path. Counts over
100 need `--force`; the hard limit is 1000.

## Current scope

Milestones 0–3 provide single notifications, controlled batches, and three
synthetic sender identities with deterministic round-robin routing. Saved
scenarios, notification listing, and cleanup remain planned. See
[NOTIGEN_SPEC.md](NOTIGEN_SPEC.md) for the roadmap and
[Tools/notigen/MANUAL_TESTING.md](Tools/notigen/MANUAL_TESTING.md) for build,
automated checks, CLI details, and recorded manual results.

macOS controls whether an accepted request appears as a desktop notification.
For persistent desktop items, set each sender to Desktop and Persistent in
System Settings > Notifications; set grouping Off for separate items. The local
senders are ad hoc signed, so authorization may need to be enabled manually and
can reset after a rebuild. Manifests report API acceptance and timing, not
human-observed visibility. Mixed batches include the sender name in each
notification subtitle because macOS may render the same generic icon for all
three sender apps in Notification Center, despite distinct icons in their app
bundles.

Development instructions are in [AGENTS.md](AGENTS.md).

## License

NotiGen is licensed under the GNU General Public License, version 2 only
(SPDX: `GPL-2.0-only`). See [LICENSE](LICENSE).
