# StrongSplit (personal clone)

A local-only iOS strength-training tracker replicating the core of the
[Strongsplit](https://strongsplit.com) app — dark terminal-style UI, monospaced
font, no backend, no subscription. SwiftUI + SwiftData, iOS 17+.

## Features

**TRAIN tab**
- Start an empty workout or launch one from a saved routine
- Live logging: weight (lb) / reps / optional RPE per set
- Set-type modifiers — tap the set number to cycle: normal → `W` warmup →
  `D` drop set → `F` failure (warmups are excluded from volume/PR math)
- "PREV" column + field placeholders show your last performance of that
  exercise (starting from a routine also prefills weights from last time)
- Rest timer after each completed set: progress bar, −15s / +15s / skip
- Elapsed-time and running-volume header, session + per-exercise notes
- Cancel discards the session; Finish prunes empty sets and saves

**ROUTINES tab**
- Build your split: named routines with exercises and target sets×reps
- Reorder / swipe-to-delete, tap an exercise to edit targets

**Exercise library**
- ~60 preset exercises grouped by muscle, searchable
- Add custom exercises with a muscle group

**HISTORY tab**
- Every completed session: date, duration, total volume
- Full read-only detail incl. set types, RPE, per-set estimated 1RM

**STATS tab**
- Exercise charts: best set / estimated 1RM (Epley) / volume over time
- Personal records list (best weight×reps + e1RM per exercise)
- Weekly volume: sets per muscle group over the last 7 days
- Body weight log with trend chart
- Export all data as pretty-printed JSON (share sheet)

**Not replicated** (need paid entitlements, extra hardware, or a backend):
Apple Watch app, Live Activities / Dynamic Island, home-screen widgets,
Apple Health / Whoop sync, sleep & nutrition tracking, subscriptions.
Units are hardcoded to **lb**.

## Project layout

```
StrongSplit.xcodeproj        — ready-made project (synced folder group)
StrongSplit/
  StrongSplitApp.swift       — @main, model container, dark/mono appearance
  ContentView.swift          — 4-tab root, seeds exercise library on first run
  Models.swift               — 7 SwiftData @Model classes
  ExerciseCatalog.swift      — preset exercise list
  Theme.swift, Components.swift — palette, mono helpers, numeric fields
  WorkoutView.swift          — train tab, active workout, rest timer, picker
  TemplatesView.swift        — routines
  HistoryView.swift          — history + session detail
  StatsView.swift            — charts, PRs, weekly volume, bodyweight, export
```

Note: the progress screen is named `StatsView`, not `ProgressView` — SwiftUI
already has a built-in `ProgressView` (the spinner). Keep that naming.

SwiftData pattern used throughout: always `context.insert(child)` **before**
appending it to a parent's relationship array.

## Install on your iPhone (free Apple ID, no $99 program)

1. Open `StrongSplit.xcodeproj` in Xcode.
2. First time only: Xcode ▸ Settings ▸ Accounts ▸ **+** ▸ sign in with your
   Apple ID. A "Personal Team" appears automatically.
3. Select the **StrongSplit** target ▸ Signing & Capabilities ▸ check
   "Automatically manage signing" ▸ Team: your Personal Team.
   If the bundle ID collides, change `com.anirudhadas.strongsplit` to anything
   unique to you.
4. Plug in your iPhone (or use Wi-Fi debugging), pick it as the run
   destination, hit **Run** (⌘R).
5. On the phone the first launch is blocked: Settings ▸ General ▸
   **VPN & Device Management** ▸ trust your developer certificate.
6. iPhone: Settings ▸ Privacy & Security ▸ **Developer Mode** must be on
   (phone reboots once).

### Free-tier gotchas
- Provisioning expires every **7 days** — the app stops launching until you
  re-run it from Xcode (data is kept; it lives in the app container).
- Max 10 App IDs per week and 3 devices on the free tier — don't repeatedly
  delete/recreate the bundle ID.
- If Xcode says the platform isn't installed: Xcode ▸ Settings ▸ Components ▸
  download **iOS**, or run `xcodebuild -downloadPlatform iOS`.
