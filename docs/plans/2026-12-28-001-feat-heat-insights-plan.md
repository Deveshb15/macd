---
title: Heat Insights - Plan
type: feat
date: 2026-12-28
topic: heat-insights
status: shipped in 0.2.0
---

# Heat Insights - Plan

## Goal

Opening mac'd answers, without a terminal: why is my Mac hot, which project or app is doing it, and is it stuck or real work. Visibility only: it shows, it doesn't act.

## Panel, top to bottom

1. **Temperature.** Large chip temperature, one-word state, and today's graph. Pointing at a moment names what was busy then.
2. **Cause card.** The likely cause, its app icon, its project and how long. Shown only for Memory tight, Stuck, Hot and Working; hidden when Cool. No action buttons.
3. **CPU, GPU, Memory.** Choosing one re-sorts the list; heat share is the default.
4. **List of projects and apps, biggest first.** A project shows the tools it is running by plain name. Script file names are never shown. Work a chat starts counts under its project, not under T3 Code. Anything that can't be read per process is one "macOS" row, so shares add up.
5. Free Up Space, Disk Map (with free space), then the existing menu items.

## Look (directions A and B combined)

- A gives the light temperature and graph; B gives the cause card, which is brighter than the other cards and has the largest icon.
- Real app icons; projects use the macOS folder icon with their tools written underneath ("Python, FFmpeg"). No nested rows, no bars.
- Rows under 1% fold into "N quiet".
- No accent colour. Colour comes only from the icons.
- The system's own menu material, light and dark. Existing menu items stay reachable at the bottom.

## Rules for the answer (first match wins)

| State | Trigger (starting values, to tune) | Says |
|---|---|---|
| Memory tight | System memory pressure is warning or critical | Who holds the most |
| Stuck | Background process above 80% of a core for 30+ min | "X looks stuck", or "X is still busy" for an app with windows |
| Hot | Chip at 80 °C or more, or macOS's thermal state serious or worse | Top project or app by heat; macOS only when nothing else has 15% |
| Warm | Chip at 60 °C or more, until it drops below 55 °C | Same as Hot, worded "warming" |
| Working | Top project or app above 10 W | "X is working hard" |
| Cool | None of the above | No card, only the word "Cool" |

A long job started by a chat is described as running, never as stuck: it may be real work.
The cause is worded as likely. macOS reports power per process, not heat per process.

## Where each number comes from

Measured on the dev Mac (M2 Max), 2026-12-28, as a normal user, from a scratch Swift program:

| Need | Source | Result |
|---|---|---|
| CPU, power, memory per process | `proc_pid_rusage` V6 (`ri_energy_nj`, times, `ri_phys_footprint`) | 833 of 1109 processes readable, 2.2 ms a pass |
| GPU time per process | IORegistry, `AppUsage` on `IOAccelerator` children | 1.4 ms a pass |
| Chip power: CPU, GPU, memory | IOReport "Energy Model" (private) | Works |
| Owning app | `responsibility_get_pid_responsible_for_pid` (private) | Traced a WebKit page to CodexBar |
| Chat for a process | `T3CODE_THREAD_ID` in the process environment | 12 ms for all processes; traced a detached job |
| Project for a chat | T3 Code's `statev2.sqlite`, opened read-only: thread to project title | Grouped a real reading into 6 projects |

- Processes owned by the system can't be read. "macOS" = chip total minus what was read.
- Heat per app = its CPU watts, plus GPU watts split by share of GPU time. The GPU part is an estimate.
- Apple's own command-line tools hide their environment. Fall back to the parent chain, then to the responsible app.

## Phases

1. **Correct the numbers.** Convert CPU ticks with `mach_timebase_info` (today CPU reads about 42x too low on Apple Silicon). Group by responsible app so menu bar apps and web pages count. Tests for both.
2. **Heat and GPU.** Power per process, chip power, GPU time, the "macOS" remainder.
3. **Projects.** Thread ID to project, tools grouped by plain name with count and running time. Without T3 Code's database, use the working folder's name. Chats with no project go under "No project".
4. **The answer.** The rules above as a pure function with one test per state, and the new panel.
5. **Today.** Sample every 15 s with the panel closed; keep one point a minute for 24 h locally.

## Limits

- No per-site names for browser tabs.
- It can say Python is running scripts, not what they are for.
- An installed app opened by a chat counts as the app. A development build counts under its project.
- Programs that start and finish between two samples are counted under macOS.
- When the Mac is idle, most power lands in "macOS": in one idle reading only 0.4 of 2.0 W could be tied to a process.
- Codex chats share one background process. Whether their jobs carry a thread ID is not tested.
- Private APIs and T3 Code's database can change. Each source must fail to "unavailable", never to a wrong number.
- Measured on one Mac. Other chips and macOS 15 are not tested.

## Privacy

Everything stays local. mac'd would newly read T3 Code project names and one environment variable from the user's own processes. Say so in the README; never store other environment values.

## Not in scope

Quit or stop buttons, alerts, fan control, network and battery pages, an overall score, AI-written explanations.
