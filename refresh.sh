#!/bin/bash
#
# alpha/refresh.sh — weekly-expiry killer.
#
# Rebuilds the app (re-signing it, which resets the free-provisioning 7-day
# clock) and installs it to every registered phone that is REACHABLE right now
# — over USB, or over the network (e.g. a Tailscale tailnet) if the phone has
# been network-paired to this Mac. Unreachable phones are skipped, not failed;
# the next daily run will catch them when they come online.
#
# Run daily (see the launchd job). A phone only needs to be reachable once
# every ~6 days to never hit the 7-day expiry wall.
#
# Edit the DEVICES list below to add/remove phones. Each entry is:
#     "Label|HARDWARE_UDID|COREDEVICE_UUID"
#   - HARDWARE_UDID  (00008...)  -> what xcodebuild -destination wants
#   - COREDEVICE_UUID            -> what devicectl install --device wants
# Get both with:  xcrun xctrace list devices   and   xcrun devicectl list devices
# ---------------------------------------------------------------------------

set -u

# Deliberately NOT under ~/Desktop: macOS TCC blocks launchd agents from reading
# Desktop/Documents/Downloads, which silently broke this automation for days.
PROJECT_DIR="$HOME/dev/alpha"
SCHEME="alpha"
BUNDLE_ID="com.anirudhadas.alpha"
LOG="$HOME/Library/Logs/alpha-refresh.log"
BUILD_ATTEMPTS=8          # retry the (flaky, device-dependent) build a few times

DEVICES=(
  "Your iPhone 15 Pro|00008130-0002081034B8001C|7EB26709-D372-5524-A0C8-3102ACF6D4A9"
  "Friend #1 iPhone 16|00008140-000222D41E2B001C|AA33BD29-58C6-56C5-B4F7-D9ABF525F57F"
  "Friend #2 iPhone (6)|00008130-0012656C0A10001C|A9C2BEC9-0DC3-50F7-B5EC-AAAD94A1505E"
)

# ---------------------------------------------------------------------------
log()  { echo "$(date '+%Y-%m-%d %H:%M:%S')  $*" | tee -a "$LOG"; }
notify(){ osascript -e "display notification \"$1\" with title \"alpha refresh\"" >/dev/null 2>&1 || true; }

mkdir -p "$(dirname "$LOG")"
cd "$PROJECT_DIR" || { log "FATAL: no project dir $PROJECT_DIR"; exit 1; }

# Only one refresh at a time. Two concurrent runs (e.g. tapping the phone
# Shortcut twice) fight over the same DerivedData and both fail.
# mkdir is atomic and, unlike flock, actually exists on macOS.
LOCK="/tmp/alpha-refresh.lock"
if ! mkdir "$LOCK" 2>/dev/null; then
  # Reclaim a lock left behind by a crashed/killed run.
  if [[ -f "$LOCK/pid" ]] && ! kill -0 "$(cat "$LOCK/pid" 2>/dev/null)" 2>/dev/null; then
    rm -rf "$LOCK"; mkdir -p "$LOCK"
  else
    log "another refresh is already running — skipping this one"
    exit 0
  fi
fi
echo $$ > "$LOCK/pid"
trap 'rm -rf "$LOCK"' EXIT

log "=========================================================="
log "refresh run starting"
# Context matters: builds behave differently over SSH (no GUI login session,
# which is where code-signing keychain access comes from).
log "  context: user=$(whoami) tty=$(tty 2>/dev/null || echo none) ssh=${SSH_CONNECTION:+yes}"

# Which CoreDevice UUIDs are reachable right now?
DEVLIST="$(xcrun devicectl list devices 2>/dev/null)"

reachable() {   # $1 = CoreDevice UUID
  # A physical device can report several statuses: "connected",
  # "available (paired)" = reachable;  "unavailable" = not.
  # NB: "unavailable" contains "available", so exclude it first.
  local line
  line="$(echo "$DEVLIST" | grep -i "$1")"
  [[ -z "$line" ]] && return 1
  echo "$line" | grep -qi "unavailable" && return 1
  echo "$line" | grep -qiE "connected|available"
}

# Build once against the first reachable device to (re)sign + refresh the
# provisioning profile. The resulting .app is signed for all registered
# devices, so we can install it to each reachable one.
build_udid=""
for entry in "${DEVICES[@]}"; do
  IFS='|' read -r label hw cd <<< "$entry"
  if reachable "$cd"; then build_udid="$hw"; break; fi
done

if [[ -z "$build_udid" ]]; then
  log "no registered phones reachable — nothing to refresh this run"
  notify "No phones reachable — will retry next run"
  exit 0
fi

# --- Preflight: how long until the app stops launching? --------------------
# Free-tier profiles live 7 days. Report the soonest expiry every run so the
# countdown is visible in the log BEFORE the app dies, and warn while there is
# still time to act.
soonest=""
for p in ~/Library/Developer/Xcode/UserData/Provisioning\ Profiles/*.mobileprovision; do
  [[ -e "$p" ]] || continue
  exp="$(security cms -D -i "$p" 2>/dev/null \
         | sed -n '/<key>ExpirationDate<\/key>/{n;s/.*<date>\(.*\)<\/date>.*/\1/p;}' | head -1)"
  [[ -n "$exp" ]] || continue
  es="$(date -j -f "%Y-%m-%dT%H:%M:%SZ" "$exp" "+%s" 2>/dev/null)" || continue
  if [[ -z "$soonest" || "$es" -lt "$soonest" ]]; then soonest="$es"; fi
done
if [[ -n "$soonest" ]]; then
  days=$(( (soonest - $(date "+%s")) / 86400 ))
  log "  provisioning profile expires in ${days}d"
  if [[ "$days" -le 2 ]]; then
    notify "alpha profile expires in ${days}d — refresh now"
  fi
else
  log "  WARNING: no provisioning profile cached — build will need to mint one"
fi

log "building against $build_udid ..."
built=""
for a in $(seq 1 "$BUILD_ATTEMPTS"); do
  out="$(xcodebuild -project alpha.xcodeproj -scheme "$SCHEME" -configuration Debug \
        -destination "id=$build_udid" -allowProvisioningUpdates build 2>&1)"
  if echo "$out" | grep -q "BUILD SUCCEEDED"; then built="yes"; break; fi
  # Record WHY, not just that it failed — a bare "attempt failed" once hid a
  # signed-out Xcode account for days while the app silently expired.
  reason="$(echo "$out" | grep -E "error:|errSec|not allowed|denied|Command .* failed" | head -2 | sed 's/^/    /')"
  log "  build attempt $a failed, retrying..."
  # Retrying cannot fix a missing Apple ID — bail out at once instead of
  # burning 8 attempts (~80s) on a guaranteed failure.
  if echo "$out" | grep -q "No Accounts"; then
    [[ -n "$reason" ]] && echo "$reason" >> "$LOG"
    log "  not retrying: no Apple ID in Xcode, retries cannot help"
    break
  fi
  if [[ -n "$reason" ]]; then
    echo "$reason" >> "$LOG"
  elif [[ "$a" == "1" ]]; then
    # Nothing matched our patterns — keep the raw tail from the first attempt
    # so the cause is never invisible again (this is how an SSH-only failure
    # stayed unexplained). First attempt only, to keep the log readable.
    echo "$out" | tail -25 | sed 's/^/    | /' >> "$LOG"
  fi
  sleep 8
done

if [[ -z "$built" ]]; then
  log "BUILD FAILED"
  # Surface the most common, human-fixable cause directly in the alert.
  if echo "$out" | grep -q "No Accounts"; then
    log "  CAUSE: Xcode has no Apple ID signed in (Xcode > Settings > Accounts)."
    # Banner only is too easy to miss for days. Make this one unmissable: the
    # app on the phone dies within 7 days of the last good build.
    notify "SIGN IN TO XCODE — app will stop working"
    osascript -e 'display alert "alpha refresh blocked" message "Xcode has no Apple ID signed in, so the free 7-day provisioning profile cannot be renewed and the app on your phone will stop launching.

Fix: Xcode > Settings > Accounts > + > Apple ID, then run refresh-alpha." as critical' >/dev/null 2>&1 &
  else
    notify "Build FAILED — app not refreshed"
  fi
  exit 1
fi

APP="$(ls -dt ~/Library/Developer/Xcode/DerivedData/alpha-*/Build/Products/Debug-iphoneos/alpha.app 2>/dev/null | head -1)"
if [[ -z "$APP" || ! -d "$APP" ]]; then
  log "BUILD SUCCEEDED but .app not found in DerivedData"
  notify "Build ok but .app missing"
  exit 1
fi
log "built: $APP"

# Install to every reachable device.
ok=(); miss=(); fail=()
for entry in "${DEVICES[@]}"; do
  IFS='|' read -r label hw cd <<< "$entry"
  if ! reachable "$cd"; then
    log "  SKIP (offline): $label"
    miss+=("$label")
    continue
  fi
  if xcrun devicectl device install app --device "$cd" "$APP" 2>&1 | grep -q "App installed"; then
    log "  OK: $label"
    ok+=("$label")
  else
    log "  INSTALL FAILED: $label"
    fail+=("$label")
  fi
done

summary="refreshed: ${#ok[@]}, offline: ${#miss[@]}, failed: ${#fail[@]}"
log "done — $summary"
notify "$summary"
log "=========================================================="
