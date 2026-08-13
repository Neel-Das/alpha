# alpha — Project Handoff

A personal iOS strength-training tracker (a from-scratch clone of the paid app
**Strongsplit**), built with SwiftUI + SwiftData. Local-only, no backend, no
account, free-tier Apple signing. This file tells a fresh session exactly how
everything is wired and how to do the three common jobs: **improve the app**,
**deploy to another phone**, or **refresh an existing install**.

> Formerly named "StrongSplit" — the whole project (folder, .xcodeproj, target,
> scheme, product, bundle id) was renamed to **alpha** on 2026-07-12. If you see
> "StrongSplit" anywhere it's stale; the only intentional leftover is the `@main`
> struct name `StrongSplitApp` in `alpha/StrongSplitApp.swift` (internal, harmless).

---

## 1. Where everything is

- **Project root:** `~/Desktop/alpha`
- **Xcode project:** `~/Desktop/alpha/alpha.xcodeproj`  (open with `open -a /Applications/Xcode.app ~/Desktop/alpha/alpha.xcodeproj`)
- **Source:** `~/Desktop/alpha/alpha/*.swift` (22 files) + `Assets.xcassets`
- **DerivedData / built app:** `~/Library/Developer/Xcode/DerivedData/alpha-<hash>/Build/Products/Debug-iphoneos/alpha.app`
  (the hash can change; find it with `ls -d ~/Library/Developer/Xcode/DerivedData/alpha-*`)
- **Persistent memory** (loaded automatically each session): `~/.claude/projects/-Users-anirudhadas/memory/strongsplit-ios-app.md` — has the same facts in condensed form.

### Identity / signing (do NOT change casually)
- **Bundle ID:** `com.anirudhadas.alpha`
- **Display name:** `alpha` (set via `INFOPLIST_KEY_CFBundleDisplayName`)
- **Apple ID:** `anirudha.das0618@gmail.com` (free **Personal Team**)
- **DEVELOPMENT_TEAM:** `AB278748HS`
- **Deployment target:** iOS 17.0. **Xcode:** `/Applications/Xcode.app` (there is
  also an Xcode-beta installed — the command line uses the non-beta one).

---

## 2. Building & running

### Simulator (fast iteration / screenshot verification)
```bash
cd ~/Desktop/alpha
xcodebuild -project alpha.xcodeproj -scheme alpha \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -configuration Debug CODE_SIGNING_ALLOWED=NO build
# then, on a booted sim (e.g. iPhone 17 Pro UDID 97D9EDFB-2DB4-4864-9F67-3F5D6AE1F7F8):
UD=97D9EDFB-2DB4-4864-9F67-3F5D6AE1F7F8
xcrun simctl install $UD <path to alpha.app>
xcrun simctl launch $UD com.anirudhadas.alpha
xcrun simctl io $UD screenshot /tmp/shot.png   # to see the UI
```

### Physical device (real deploy)
```bash
cd ~/Desktop/alpha
xcodebuild -project alpha.xcodeproj -scheme alpha -configuration Debug \
  -destination 'id=<HARDWARE_UDID>' -allowProvisioningUpdates build
```
Then install + launch with **devicectl** (see §4). `-allowProvisioningUpdates`
auto-registers a new device and regenerates the free provisioning profile.

### Debug launch args (simulator only — inert on a normal launch)
Pass after `simctl launch ... com.anirudhadas.alpha`:
- `--demo` — seed fake data to preview the UI (does NOT run the real importer)
- `--skip-health` — suppress the Apple Health auth sheet
- `--section <muscles|overview|measure|routines|access>` — scroll Train page to a section
- `--muscle-rotation <deg>` — set the 3D muscle-figure angle
- `--select-chart` — show the measure-chart scrub bubble
- `--start-workout` / `--start-routine` / `--start-exercise` / `--open-picker` — drive the live-workout flow
- `--open-routine-picker` / `--routines-tab` / `--open-routine-preview`
- `--open-session` / `--open-exercise` (jumps to History and pushes detail)
- `--log-measure`, `--open-activities`, `--measure-4w`

---

## 3. FREE-TIER LIMITS — read before adding devices

The Apple ID is a **free Personal Team**. This means:
- **7-day expiry.** Every installed copy stops opening after ~7 days. To revive it,
  the phone must be brought back to THIS Mac and the app re-installed (rebuild →
  install → the user re-trusts if needed). It does NOT renew over the air.
- **3 devices per year, hard cap.** As of this handoff **all 3 are used**:
  1. anirudha's iPhone (iPhone 15 Pro / the "27.0" one, UDID `00008130-0002081034B8001C`)
  2. Friend #1 — iPhone 16 (`00008140-000222D41E2B001C`)
  3. Friend #2 — iPhone 16 "iPhone (6)" (`00008130-0012656C0A10001C`)
  **A 4th device cannot be added** until the yearly reset, unless the user upgrades
  to a paid Apple Developer Program ($99/yr — which also removes the 7-day expiry).
- No HealthKit, no push, no app groups, etc. (restricted capabilities).

---

## 4. Deploying to a phone — the exact, battle-tested procedure

This was painful to get working; follow it precisely.

**Prereqs on the phone (user does these):**
1. Connect with a **real USB-C data cable** directly into the Mac (NOT a hub, NOT a
   charge-only cable — flaky/charge-only cables were the single biggest time sink).
2. Unlock the phone, tap **Trust This Computer** + passcode.
3. **Developer Mode** must be ON: Settings ▸ Privacy & Security ▸ Developer Mode.
   NOTE: that toggle is **hidden until the Mac attempts a development install** — so
   the *first* build attempt will fail with "Developer Mode disabled", which is what
   makes the toggle appear. Then toggle On → phone reboots → confirm after reboot.

**Get the device's IDs:**
```bash
xcrun xctrace list devices | grep -v Simulator   # gives the HARDWARE UDID (00008...)
xcrun devicectl list devices                     # gives the CoreDevice UUID (used by devicectl install/launch)
```
`xcodebuild` wants the **hardware UDID** (`00008...`); `devicectl` wants the
**CoreDevice UUID**. They are different — don't mix them up.

**The connection is often flaky, so use a retry loop** (this is how both friends'
phones got done — it hammers build+install until a stable window lands):
```bash
cat > /tmp/deploy.sh <<'EOF'
#!/bin/bash
DEV=<HARDWARE_UDID>            # e.g. 00008130-0012656C0A10001C  (xcodebuild)
DEVCTL=<COREDEVICE_UUID>       # e.g. A9C2BEC9-...               (devicectl)
APP=$(ls -d ~/Library/Developer/Xcode/DerivedData/alpha-*/Build/Products/Debug-iphoneos/alpha.app | head -1)
cd ~/Desktop/alpha
for attempt in $(seq 1 40); do
  echo "=== attempt $attempt ==="
  out=$(xcodebuild -project alpha.xcodeproj -scheme alpha -configuration Debug -destination "id=$DEV" -allowProvisioningUpdates build 2>&1)
  if echo "$out" | grep -q "BUILD SUCCEEDED"; then
    sleep 2
    if xcrun devicectl device install app --device "$DEVCTL" "$APP" 2>&1 | grep -q "App installed"; then
      echo "INSTALL_OK"; exit 0
    fi
  elif echo "$out" | grep -qi "Developer Mode disabled"; then echo "waiting_for_devmode"; fi
  sleep 8
done
echo "GAVE_UP"; exit 1
EOF
chmod +x /tmp/deploy.sh && /tmp/deploy.sh
```
Run it in the background (`run_in_background`) so device flickers don't kill it.

**Final step (always required for free signing):** launching from CLI will fail with
a "profile has not been explicitly trusted" security error — that's EXPECTED. The
user must, once per phone:
Settings ▸ General ▸ **VPN & Device Management** ▸ tap `anirudha.das0618@gmail.com`
▸ **Trust**. Then open **alpha** (the wolf icon) from the home screen.

**Refreshing an existing install (after 7-day expiry or a code change):** same as
above — connect the phone, run the deploy loop. Data on the device is preserved
across re-installs (same bundle id). No need to re-trust unless the cert changed.

---

## 4b. Automated weekly-expiry refresh (`refresh.sh` + launchd)

To kill the 7-day-expiry hassle, there's a scheduled auto-refresh:
- **`refresh.sh`** (project root) — rebuilds (which re-signs → resets the 7-day
  clock) and installs to every registered phone **reachable at that moment**.
  Offline phones are skipped (not failed); the next run catches them. Logs to
  `~/Library/Logs/alpha-refresh.log` + posts a macOS notification. Edit the
  `DEVICES=(...)` array (`Label|HARDWARE_UDID|COREDEVICE_UUID`) to add phones.
- **`~/Library/LaunchAgents/com.anirudhadas.alpha.refresh.plist`** — runs it
  **daily at noon** (loaded via `launchctl bootstrap gui/$(id -u) <plist>`).
  Daily, not weekly, so each phone only needs to be reachable once per ~6 days.

Two non-obvious gotchas baked into `reachable()`: devicectl's status column can
be `connected` OR `available (paired)` (both reachable) or `unavailable` (not) —
and `unavailable` substring-contains `available`, so the check must exclude
`unavailable` first, THEN accept `connected|available`.

### 4b-i. Hard-won operational gotchas — DO NOT regress these

Four separate bugs made this automation silently dead for days at a time. Each
fix is load-bearing:

1. **Project must NOT live in `~/Desktop`** (or Documents/Downloads). macOS TCC
   blocks launchd agents from *reading file contents* there — the agent failed
   every day with `/bin/bash: refresh.sh: Operation not permitted` while
   `launchctl list` showed it loaded. Hence `PROJECT_DIR="$HOME/dev/alpha"`.
   Same reason an iCloud-Drive trigger folder does **not** work
   (`~/Library/Mobile Documents` is TCC-protected too; the agent got `runs = 0`).
2. **Never build over plain SSH.** SSH sessions run outside the GUI login
   session, so `codesign` can't reach the login-keychain key and every build dies
   with `errSecInternalComponent` / `Command CodeSign failed`. The phone Shortcut
   therefore calls **`refresh-remote.sh`**, which does
   `launchctl kickstart -k gui/$(id -u)/com.anirudhadas.alpha.refresh` — running
   the build *inside* the GUI session — then tails the log for a real result.
   No password is stored anywhere.
3. **Concurrency lock**: two overlapping runs (e.g. double-tapping the Shortcut)
   fight over one DerivedData and both fail. Lock uses **`mkdir`**, not `flock`
   — `flock` does not exist on macOS, and `if ! flock ...` would make *every*
   run exit immediately.
4. **Failure logging must never be silent.** Unmatched errors dump the raw
   output tail; `No Accounts` breaks out instead of burning 8 retries and raises
   a **critical `display alert`** (a notification banner got ignored for 3 days
   while the app expired). Every run also logs
   `provisioning profile expires in Nd` and warns at ≤2 days.

**The recurring manual step (unavoidable on the free tier):** Xcode's Apple ID
session drops every few weeks → `error: No Accounts` → profiles can't be renewed.
Fix is 30 seconds by hand: Xcode → Settings → Accounts → **+** → Apple ID, then
`refresh-alpha`. It cannot be automated: no CLI exists to add an Xcode account
and sign-in requires interactive 2FA. The only hands-off cure is the **paid**
Developer Program, which unlocks App Store Connect API keys
(`-authenticationKeyPath/-authenticationKeyID/-authenticationKeyIssuerID`) and
1-year profiles. The daily run exercises the account daily, so a dropped session
alerts ~5 days before the app actually stops launching.

**Manual triggers:** `refresh-alpha` (zsh alias) on the Mac; the "alpha refresh"
iPhone Shortcut (Run script over SSH → `/bin/bash "$HOME/dev/alpha/refresh-remote.sh"`,
needs Remote Login ON; prefer host `Anirudhas-MacBook-Pro.local` over the DHCP IP).

**Scope/limits:** this only refreshes YOUR phone hands-free (it's USB/LAN-reachable
to this Mac). Friends' phones off-network won't refresh unless network-paired +
reachable (e.g. same Mac over a Tailscale tailnet, phone USB-paired once first) —
and even then CoreDevice network discovery over a VPN is unreliable and
`-allowProvisioningUpdates` may need re-auth it can't do headless. For true
zero-hassle multi-person, the real answer is the paid Developer Program +
TestFlight.

---

## 4c. Widget extension & in-workout Live Activity

There is a second target, **`alphaWidgets`** (a Widget Extension, bundle
`com.anirudhadas.alpha.alphaWidgets`), embedded in the app. It currently hosts
one thing: an **in-workout Live Activity** (Lock Screen + Dynamic Island) that
mirrors the live-workout progress bar (blue, completed/total sets) and a purple
rest countdown. Files:
- `Shared/WorkoutActivityAttributes.swift` — the ActivityKit contract, compiled
  into BOTH targets (kept in `Shared/` so it isn't swept up by the app's
  synchronized folder group). `ContentState` = completedSets/totalSets +
  restStart/restEnd + title.
- `alphaWidgets/WorkoutLiveActivity.swift` — the widget UI (Lock Screen view +
  Dynamic Island). Rest timer/bar use native `Text(timerInterval:)` /
  `ProgressView(timerInterval:)` so they animate without any updates.
- `alphaWidgets/alphaWidgetsBundle.swift` — `@main WidgetBundle`.
- `alphaWidgets/Info.plist` — `NSExtension` → `com.apple.widgetkit-extension`.
- `alpha/LiveActivityController.swift` — start/update/end, all **local** (no push
  token). Driven from `ActiveWorkoutView` via `.onChange(of: liveSignature)`;
  ended in `finish()`/`cancel()`/`onDisappear`.
- App target has `INFOPLIST_KEY_NSSupportsLiveActivities = YES`.

**Why this works on the free tier:** Live Activities update in-process through
ActivityKit ContentState — they do NOT need App Groups or the push entitlement
(both blocked for free teams). A home-screen widget, by contrast, WOULD need an
App Group to read app data and is therefore still blocked (see §3).

**Adding the target (how it was done, since Xcode's GUI wasn't available):** the
target was added programmatically with the Ruby `xcodeproj` gem. System Ruby 2.6
can't build it; install a modern Ruby first: `brew install ruby`, then
`$(brew --prefix ruby)/bin/gem install xcodeproj`. The project uses Xcode-16
synchronized folder groups (`objectVersion = 77`), so shared files live outside
`alpha/` and are added to targets explicitly. Always back up
`alpha.xcodeproj/project.pbxproj` before such surgery.

**Deploying this to a phone:** the extension has its own App ID
(`…alpha.alphaWidgets`) that `-allowProvisioningUpdates` will auto-register on
first device build — this counts against the free team's 10-App-IDs-per-7-days
limit. Local Live Activities need no extra capability, so the normal deploy loop
(§4) works unchanged.

---

## 4d. Per-gym routine locations + map view

Routines can be tied to a **gym**, and one workout (e.g. "Push") can exist at
several gyms with different loads. Model (`Models.swift`):
- **`GymLocation`** (`@Model`) — reusable gym: `label`, optional
  `latitude`/`longitude` (nil = label-only, no pin), `coordinate` helper.
  Registered in `StrongSplitApp.swift`'s `modelContainer`.
- **`RoutineTemplate.location: GymLocation?`** — the gym a variant belongs to.
  Multiple templates sharing a `name` at different gyms = the same workout at
  different gyms.
- **`WorkoutSession`** gains `locationLabel`/`latitude`/`longitude` — a snapshot
  copied from the routine's gym at start (`RoutinePreviewView.start()`), so a
  logged session's map is stable.

UX (`TemplatesView.swift`):
- The routines list **groups templates by name** (`groupedRoutines`) — one card
  per workout. Card shows a gym chip ("San Ramon Rd" or "N gyms").
- Tapping a single-gym workout opens its preview; a multi-gym workout opens the
  **`RoutineGymChooser`** ("WHERE ARE YOU TRAINING?") → picks the variant.
- Long-press a card → "Add this workout at another gym" (`addVariant`, seeds
  exercises from the first variant).
- Editor (`TemplateDetailView`) has a GYM row → **`GymLocationPicker`**
  (pick existing / add via current GPS or label-only).
- Map header (**`RoutineMapHeader.swift`**, MapKit `Map` + `Marker`) shows at the
  top of `RoutinePreviewView` and `SessionDetailView`. Label-only gyms render a
  chip instead of a map.
- **`LocationManager.swift`** — one-shot CoreLocation fix + `CLGeocoder` reverse
  geocode; returns nil gracefully if denied (like `HealthKitManager`).

**Free tier:** MapKit display needs no entitlement. Current GPS needs
`INFOPLIST_KEY_NSLocationWhenInUseUsageDescription` (set on the app target via
the `xcodeproj` gem) — allowed on the free team, one-time permission prompt.
Verified end-to-end on the simulator (permission prompt, GPS→"San Ramon Rd"
reverse geocode, map render, grouping, chooser).

**Migration:** new model + optional fields → SwiftData lightweight migration is
automatic. Existing routines migrate to no gym and keep working; no reseed.
(Verified: schema migration runs on an existing store and the app launches fine.)

### Per-gym exercise progress (scoping)
`WorkoutSession.gym` (`@Relationship`, inverse `GymLocation.sessions`) is set at
start alongside the snapshot. All per-exercise history reads are scoped through
one helper — **`sessionsScoped(_ sessions:, toGym:)`** (`SessionDetailView.swift`):
a session counts if `session.gym == routineGym` **OR** `session.gym == nil`
(untagged = shared baseline visible at every gym, per the user's choice). This is
threaded into: `previousSets(for:gym:context:)` (prev/prefill, 6 call sites),
`OneRMPills` (`gym:` param), `ExerciseChartSection` (call sites pass pre-scoped
sessions), and the PR-celebration haptic (`fireCompletionHaptic`). Net effect: a
PR/weight hit at one gym never shows in the same routine at another gym, but
pre-gym history seeds both. **If you add a new history-read site, route it
through `sessionsScoped` or the isolation breaks.**

---

## 5. First-Xcode-launch / environment gotchas

- If `xcodebuild` says *"You have not agreed to the Xcode license"* after an Xcode
  update: the USER must run `sudo xcodebuild -license accept` in Terminal (needs
  their Mac password — the agent cannot type sudo passwords).
- If the phone's iOS version isn't installed: `xcodebuild -downloadPlatform iOS`
  (multi-GB, run in background).
- `open -a Xcode` may fail right after an update ("-10664" / LaunchServices can't
  find it) — launch Xcode once from the Dock/Finder to finish its post-update setup.

---

## 6. App architecture (for improvements)

SwiftData models in `Models.swift`: `WorkoutSession`, `ExerciseEntry`, `SetEntry`,
`RoutineTemplate`, `TemplateExercise`, `BodyWeightEntry`, `MeasurementEntry`,
`ExerciseDefinition`. `MuscleGroup` enum → `BodyPart` grouping.

Screens / tabs (in `ContentView.swift` TabView):
- **TRAIN** — `TrainHomeView.swift`. Top: interactive 3D muscle diagram
  (`MuscleDiagram.swift`, drag to flip front/back, snaps to face). Then Overview
  (weekly sets-per-muscle ranking bars + 10–20 goal zone + year strip + totals),
  Measure (weight/body-fat/waist with a scrubable trend chart + timeframe pills),
  ACCESS grid, floating blue **Start** pill. Routines section was REMOVED from here.
- **ROUTINES** — `TemplatesView.swift`. Rich cards; tapping one opens
  `RoutinePreviewView` which renders like the live workout (built from a *transient,
  non-persisted* session) with a Start button + edit menu.
- **HISTORY** — `HistoryView.swift` + `SessionDetailView.swift` (session detail,
  per-exercise detail with Brzycki 1RM pills and the dual-axis weight×reps chart).
- **STATS** — `StatsView.swift` (charts, PRs, bodyweight, JSON export).

Live workout: `WorkoutView.swift` — status header (elapsed/rest/progress),
`ActiveWorkoutView`, `ActiveExerciseView`, the ruler/wheel `SetPickerSheet`,
`RoutinePickerSheet`, `ExercisePickerSheet`. `LogMeasurementSheet.swift` and
`ActivitiesSheet.swift` are the ruler-picker sheets for measurements / weekly targets.

Support: `Theme.swift` (colors/formatting), `Haptics.swift` (central haptics),
`Components.swift`, `Export.swift`, `ExerciseCatalog.swift`, `SVGPath.swift`
(SVG-path→SwiftUI Path parser), `MuscleAnatomyData.swift` (ported muscle vector data).

### Design system
- **Purple `#B35AC8`** (`Theme.accent`) = primary accent (tabs, buttons, selected pills).
- **Green** (`Theme.progress`, 0.35/0.90/0.45) = **progress & completion ONLY**:
  checked-off sets, positive change %, 1RM-up pill, the weekly goal zone.
- **Blue** (`Theme.blue`) = Start pill, measurement charts, %-progress bar (deliberate).
- Pure-black bg, monospaced "terminal" font throughout, lb units hardcoded.

### App icon
Side-profile wolf mascot with a purple eye. The user supplied `~/Desktop/wolf.png`;
`wolf_icon.py` (in project root) recolors just the eye to `#B35AC8` and squares it to
1024×1024. Output lives at `alpha/Assets.xcassets/AppIcon.appiconset/icon.png`; source
saved as `app_icon_source.png`. **iOS caches icons** — to see a changed icon, delete
the app then rebuild+install (a plain relaunch won't update it).

### HealthKit
`HealthKitManager.swift` still exists and is called, but the HealthKit **entitlement
was stripped** (free teams can't sign it) — so every Health call no-ops gracefully at
runtime. If the user ever gets a paid account, re-add the HealthKit capability +
entitlements file to turn it back on.

### Muscle diagram data
Anatomical paths ported from the MIT-licensed `soroojshehryar/react-muscle-highlighter`
repo (attribution is in the Settings ▸ ACKNOWLEDGEMENTS section). Male dataset, front
viewBox `0 0 724 1448`, back shifted +724 in x. Generated by `scratchpad/gen_anatomy.py`
during the original build.

---

## 7. Seeded data & how to change it (`StrongsplitImport.swift`)

On first launch the app imports the user's REAL history from the original app:
- **Sessions** — embedded CSV verbatim (5 sessions: 07-04 lower, 07-05 upper,
  07-07 lower, 07-08 push, 07-10 upper; 63 sets incl. uncompleted ones; rest 90s).
- **Routines** — the user's canonical `routineDefinitions` (upper/lower/push), NOT
  derived from sessions.
- **Bodyweight** — `bodyWeights` array (2025–2026 history, 34 entries).

**Versioned re-seeds** push corrected data to an already-installed phone without a
delete/reinstall (both run every launch from `ContentView.task`):
- `routinesVersion` (currently **2**) + `reseedRoutinesIfOutdated` — bump when
  `routineDefinitions` changes; replaces only routines.
- `dataVersion` (currently **1**) + `reseedDataIfOutdated` — bump when the session
  CSV or bodyweights change; wipes + re-imports sessions/bodyweight/measurements.
  (Destructive to any workouts logged on-device since — intended, one-time per bump.)

So: to update the user's historical data, edit the CSV/arrays and **bump the relevant
version constant**, then redeploy. The change lands on next launch.

---

## 8. Verification workflow (how the whole app was built)

Every change was verified by: build for simulator (`CODE_SIGNING_ALLOWED=NO`) →
`simctl install`/`launch` (fresh install, or with a `--` debug arg) →
`simctl io screenshot` → read the screenshot. Prefer a **fresh** `simctl uninstall`
+ `install` when testing seed/migration or icon changes (both cache otherwise). The
iPhone 17 Pro sim `97D9EDFB-2DB4-4864-9F67-3F5D6AE1F7F8` was the standard target.

---

## 9. Quick "I just want to..." index

- **Add a feature / fix UI** → edit `alpha/*.swift`, verify on simulator (§2, §8), then
  redeploy to the phone (§4).
- **Refresh the app on my phone (expired or new build)** → connect phone, run the
  deploy loop (§4). No data loss.
- **Give it to another friend** → FIRST check the 3-device limit (§3) — likely maxed
  out. If room exists: connect phone, enable Developer Mode, run deploy loop (§4),
  friend trusts the cert.
- **Change the app icon** → replace `AppIcon.appiconset/icon.png` (1024², no alpha),
  delete app from phone, rebuild+install.
- **Correct the historical data** → edit `StrongsplitImport.swift`, bump `dataVersion`
  or `routinesVersion` (§7), redeploy.
