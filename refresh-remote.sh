#!/bin/bash
# Entry point for the iPhone Shortcut ("Run script over SSH").
#
# Why this exists instead of calling refresh.sh directly:
# an SSH session lives outside the GUI login session, so `codesign` cannot reach
# the private key in the login keychain and every build dies with
#   ...alphaWidgets.debug.dylib: errSecInternalComponent
#   Command CodeSign failed with a nonzero exit code
# Kicking the launchd agent instead runs the build *inside* the GUI session,
# where the keychain is unlocked. No password needs to live in any script.

set -u
LOG="$HOME/Library/Logs/alpha-refresh.log"
AGENT="gui/$(id -u)/com.anirudhadas.alpha.refresh"

launchctl kickstart -k "$AGENT" 2>/dev/null || {
  echo "could not start the refresh agent — is it loaded? (launchctl list | grep alpha)"
  exit 1
}

# Wait for the run to land so the Shortcut shows a real result, not silence.
for _ in $(seq 1 90); do
  sleep 2
  if tail -4 "$LOG" 2>/dev/null | grep -qE "done —|BUILD FAILED|No phones reachable"; then
    break
  fi
done

tail -4 "$LOG" 2>/dev/null | grep -E "done —|BUILD FAILED|No phones reachable|CAUSE:" \
  || echo "still running — check again in a moment"
