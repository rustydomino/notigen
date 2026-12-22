# NotiGen

NotiGen is a Swift CLI for generating local macOS notifications and repeatable
notification workloads for manual testing. It uses a bundled, synthetic sender
app named **NotiGen Default** (`dev.notigen.sender.default`).

## Build

```sh
sh Tools/notigen/build.sh
```

The CLI is `Tools/notigen/build/notigen`. Check the sender and authorization:

```sh
Tools/notigen/build/notigen doctor
Tools/notigen/build/notigen sender authorize --sender default
```

Send one notification or a controlled batch:

```sh
Tools/notigen/build/notigen send --title "Test" --body "Hello" --id example-001
Tools/notigen/build/notigen batch --count 20 --interval-ms 100 \
  --sender default --grouping unique --prefix "Dismissal test"
```

Batch runs write a JSON manifest named `notigen-run-<run-id>.json` in the
current directory. Use `--output PATH` to choose another new path. Counts over
100 need `--force`; the hard limit is 1000.

## Current scope

Milestones 0–2 provide one sender, single notifications, and controlled
single-sender batches with unique/shared/no thread grouping. Other planned work,
including additional senders, saved scenarios, listing, and cleanup, is not
implemented yet. See [NOTIGEN_SPEC.md](NOTIGEN_SPEC.md) for the roadmap and
[Tools/notigen/MANUAL_TESTING.md](Tools/notigen/MANUAL_TESTING.md) for build,
automated checks, CLI details, and recorded manual results.

macOS controls whether an accepted request appears as a desktop notification.
For persistent desktop items, set NotiGen Default to Desktop and Persistent in
System Settings > Notifications; set grouping Off for separate items. The local
sender is ad hoc signed, so authorization may need to be enabled manually and
can reset after a rebuild. Manifests report API acceptance and timing, not
human-observed visibility.

Development instructions are in [AGENTS.md](AGENTS.md).

## License

NotiGen is licensed under the GNU General Public License, version 2 only
(SPDX: `GPL-2.0-only`). See [LICENSE](LICENSE).
