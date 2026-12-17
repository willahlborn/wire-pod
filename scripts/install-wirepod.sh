#!/usr/bin/env bash
# Idempotent wire-pod install/upgrade. Safe to re-run.
set -euo pipefail

REF="${WIREPOD_REF:-main}"
DIR=/opt/wire-pod
MARKER="$DIR/.tf-installed-ref"

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq git ca-certificates curl

# HTTPS clone (wire-pod's updater breaks on SSH remotes)
if [[ ! -d "$DIR/.git" ]]; then
  git clone https://github.com/kercre123/wire-pod "$DIR"
fi

cd "$DIR"
git fetch --quiet origin "$REF"
TARGET_SHA="$(git rev-parse FETCH_HEAD)"
PATCH_SUM="$(cat /root/wirepod-patches/*.patch 2>/dev/null | sha256sum | cut -c1-12)"
STATE="$TARGET_SHA+$PATCH_SUM"

if [[ -f "$MARKER" && "$(cat "$MARKER")" == "$STATE" ]] && systemctl is-active --quiet wire-pod; then
  echo "wire-pod already at $STATE and running. Nothing to do."
  exit 0
fi

systemctl stop wire-pod 2>/dev/null || true
git checkout --quiet --force "$TARGET_SHA"

# Local patches (e.g. Anthropic compat: no top_p)
for p in /root/wirepod-patches/*.patch; do
  [[ -e "$p" ]] || continue
  echo "Applying $(basename "$p")"
  git apply "$p"
done

# STT=vosk makes setup.sh non-interactive. Only needed on first install.
[[ -f "$MARKER" ]] || STT=vosk ./setup.sh
./setup.sh daemon-enable

systemctl daemon-reload
systemctl enable --now wire-pod
echo "$STATE" > "$MARKER"

# Verify
for i in {1..30}; do
  curl -fsS -o /dev/null http://127.0.0.1:8080 && { echo "wire-pod up at $TARGET_SHA"; exit 0; }
  sleep 2
done
echo "wire-pod did not answer on :8080" >&2
journalctl -u wire-pod --no-pager -n 50 >&2
exit 1
