# Runaway — find out when a process has been draining your battery for minutes

[![CI](https://github.com/monsefknk/Runaway/actions/workflows/ci.yml/badge.svg)](https://github.com/monsefknk/Runaway/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue)
![License: MIT](https://img.shields.io/badge/license-MIT-green)

A browser tab stuck in a loop, a dev server spinning, a sync agent that never settles: on battery, one runaway process can cost you hours, and you only notice when the fans spin up or the percentage drops. Runaway sits in the menu bar and watches how much CPU each of your processes uses **over time**. When one has averaged more than 80% of a core for five minutes, you get a notification with a button to quit it. By default it only watches while you're on battery.

| Running hot | All calm |
|---|---|
| ![Runaway showing two processes running hot](screenshots/hot-light.png) | ![Runaway with nothing running hot](screenshots/calm-light.png) |
| ![The same, in dark mode](screenshots/hot-dark.png) | ![The calm state in dark mode](screenshots/calm-dark.png) |

<!-- GIF placeholder: unplug → a stuck tab burns CPU → notification → Quit -->

## Features

- **Sustained use, not spikes.** A process has to average over the line for the whole window (80% of a core for 5 minutes by default), so a build or a page load won't set it off. There's slack before it counts as cooled down, so a process hovering at the line doesn't flap.
- **A notification with Quit and Ignore.** Quit asks politely first (like ⌘Q, so apps can save); click again to force it.
- **Knows whose helper it is.** "Google Chrome Helper (Renderer)" is shown as part of Google Chrome.
- **Only on battery** unless you choose Always, which is what you want on a desktop Mac.
- **Stays out of your way.** It ignores the app you're using (and its helpers), and any app you tell it to ignore.
- A **"Busiest right now"** list that refreshes every 2 seconds while the menu is open.
- **Light on the battery it's guarding.** A pass over ~800 processes takes about 1.5 ms: every 15 s while watching, once a minute while paused. It idles at 0.0% CPU.
- Public APIs only: libproc for CPU time, IOKit for the power source, UserNotifications for alerts.

## Install

1. Download `Runaway.zip` from the [latest release](https://github.com/monsefknk/Runaway/releases/latest), unzip it and move **Runaway** to Applications.
2. The first time you open it, macOS will block it because it isn't notarized: open **System Settings → Privacy & Security** and click **Open Anyway**.
3. Turn on **Open at login** in the menu.

A Homebrew cask is on the roadmap.

## Usage

Runaway needs nothing from you until something runs away. Then:

- **Quit** sends the process a polite quit; **Force Quit** (the same button, a second time) ends it.
- The **eye** button (or **Ignore This App** in the notification) stops alerts for that app for good. Clear the list in the menu.
- Change the line under **Alert above … for …** (50%, 80%, 100% or 200% of a core, for 2 to 20 minutes), and choose **On battery** or **Always**.

### From the command line

```bash
/Applications/Runaway.app/Contents/MacOS/Runaway -list       # the busiest processes over two seconds
/Applications/Runaway.app/Contents/MacOS/Runaway -selftest   # starts a busy process and checks Runaway catches it
```

```
✓ flagged yes (pid 9966) at 100% after 10 s with a 50%/10 s rule
```

## How it works

- `Sampler` lists processes with `proc_listallpids` and reads each one's CPU time with `proc_pid_rusage`. Those times are Mach ticks (41.67 ns each on Apple silicon), so they're converted with `mach_timebase_info`. Names and paths are cached per process start time.
- `Watcher` (in **RunawayKit**, pure Swift) keeps a short history per process, at least 10 s between points, and computes the average over the rule's window from the newest point that's at least a window old. A reused pid starts over. Each episode is announced once.
- `Apps` maps a helper's executable to the outermost `.app` around it, which gives the app name, the icon and the key that Ignore remembers.

```bash
cd RunawayKit && swift test   # 12 tests: windows, bursts, multi-core, cooling down, pid reuse, helpers
```

## Build from source

```bash
brew install xcodegen
xcodegen generate
open Runaway.xcodeproj
```

Requires Xcode 16 or later. `Runaway -snapshot screenshots` re-renders the images in this README.

## Roadmap

- Homebrew cask
- "Snooze for an hour" from the notification
- Per-app thresholds (a video export may be allowed more)
- A small CPU history graph per process
- Energy impact alongside CPU

## Known limitations

- **Your processes only.** System daemons such as `kernel_task`, `WindowServer` or `mds_stores` belong to other users; their CPU time can't be read without admin rights, and Runaway couldn't quit them anyway. Activity Monitor shows them.
- **Notifications need your permission.** macOS asks the first time Runaway has something to report. If you say no, the menu bar icon still turns into a flame with a count.
- **CPU, not energy.** GPU-heavy work isn't counted.
- Quitting a helper (a browser's renderer, say) ends what it was running, usually one tab, and the app carries on.
- **Not signed or notarized** (that needs a paid Apple Developer account). Use **Open Anyway** as described above, or run `xattr -dr com.apple.quarantine /Applications/Runaway.app`.

## Contributing

Bug reports and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

MIT © Monsef Kounka
