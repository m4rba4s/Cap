#!/bin/bash
# usage: run.sh <app-binary> <out-dir> <static|busy>
set -uo pipefail
BIN="$1"
OUT="$2/$3"
SCENE="$3"
HERE="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$OUT/profile/logs" "$OUT/rec"
cat > "$OUT/store.json" <<'JSON'
{"general_settings":{"theme":"dark","hasCompletedStartup":true,"hasCompletedOnboarding":true,"enableNotifications":false,"enableTelemetry":false,"recordingCountdown":0,"enableUpdateChecks":false},"recording_start_safety":{"confirmBeforeRecordingWithoutMicrophone":false},"recording_settings":{"micName":null}}
JSON

launch() {
  local log="$1"; shift
  env CAP_GPUI_APP_DATA_DIR="$OUT/profile" CAP_GPUI_LOG_DIR="$OUT/profile/logs" \
    CAP_GPUI_RECORDINGS_DIR="$OUT/rec" CAP_GPUI_TAURI_STORE="$OUT/store.json" \
    CAP_GPUI_NO_TRAY=1 CAP_GPUI_NO_MENUS=1 CAP_GPUI_LOCALE=en CAP_GPUI_AUTO_NO_MIC=1 RUST_BACKTRACE=1 \
    RUST_LOG="warn,cap_gpui=info,cap_recording=info,cap_enc_ffmpeg=info" \
    "$@" "$BIN" > "$log" 2>&1 &
  echo $!
}

BUSY_PID=""
if [ "$SCENE" = busy ]; then
  cat > "$OUT/busy.command" <<'SH'
#!/bin/bash
while :; do date +%s.%N; done
SH
  chmod +x "$OUT/busy.command"
  open "$OUT/busy.command"
  sleep 3
fi

PID=$(launch "$OUT/record.log" CAP_GPUI_AUTO_RECORD=studio:60)
echo "app pid $PID"
for _ in $(seq 1 240); do
  grep -q "recording started" "$OUT/record.log" && break
  sleep 0.25
done
START=$(python3 -c 'import time; print(time.time())')
echo "recording started seen at $START" | tee "$OUT/timeline.txt"
for _ in $(seq 1 22); do
  sleep 0.5
  NOW=$(python3 -c "import time; print(round(time.time()-$START,2))")
  find "$OUT/rec" -path '*display*' -name '*.m4s*' -exec stat -f "$NOW %z %N" {} \; >> "$OUT/timeline.txt"
done
kill -KILL "$PID"
KILLED=$(python3 -c "import time; print(round(time.time()-$START,2))")
echo "killed at +$KILLED s" | tee -a "$OUT/timeline.txt"
sleep 1
[ -n "$BUSY_PID" ] && kill "$BUSY_PID" 2>/dev/null
pkill -f busy.command 2>/dev/null || true
cp -R "$OUT/rec" "$OUT/crashed-copy"
python3 -I "$HERE/probe_boxes.py" "$OUT/crashed-copy" > "$OUT/crashed-boxes.txt" 2>&1
cat "$OUT/crashed-boxes.txt"

PID=$(launch "$OUT/recover.log" CAP_GPUI_AUTO_RECOVER=1)
for _ in $(seq 1 240); do
  grep -qE "Successfully recovered recording|recover.*(failed|error)" "$OUT/recover.log" && break
  sleep 0.25
done
sleep 4
kill -KILL "$PID" 2>/dev/null
grep -iE "recover|fragment" "$OUT/recover.log" | sed -e 's/\x1b\[[0-9;]*m//g' | cut -c1-300
find "$OUT/rec" -name 'display.mp4' -print0 | while IFS= read -r -d '' f; do python3 -I "$HERE/probe_boxes.py" "$(dirname "$f")"; done | grep -E '== |mdhd|stsz' | tee "$OUT/recovered.txt"
echo "== $SCENE summary: killed +$KILLED s"
tail -3 "$OUT/timeline.txt"
