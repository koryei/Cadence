#!/bin/bash
# Runs the 2.0.0 benchmark three times on this Mac, shows a full-screen status page, and
# measures the idle memory of the app. Run it by hand in Terminal and leave Terminal open.
# Everything stays in ~/cadence-bench-m4; the results end up on the Desktop.
set -uo pipefail

COMMIT=6361e0c7f9fcea43e74dace7eceacca484062c91
PASSES=3
W="$HOME/cadence-bench-m4"
REPO="$W/Cadence"
OUT="$W/results"
PAGE="$W/status.html"
FAILED=0

say() { echo "== $*"; echo "$(date '+%H:%M') $*" >> "$OUT/log.txt"; }
die() { echo "error: $*" >&2; exit 1; }

[ "$(uname -sm)" = "Darwin arm64" ] || die "this needs a Mac with Apple silicon"
xcode-select -p >/dev/null 2>&1 || die "install Apple's command line tools first: xcode-select --install"
command -v swift >/dev/null && command -v git >/dev/null || die "swift and git are needed"
pmset -g batt | grep -q 'AC Power' || die "plug the Mac in first"
pgrep -x Cadence >/dev/null && die "quit Cadence first (its menu bar icon, then Quit)"
[ "$(df -g "$HOME" | awk 'NR==2 {print $4}')" -ge 12 ] || die "at least 12 GB of free space is needed"

mkdir -p "$OUT"
caffeinate -dimsu -w $$ &

# state, step, minutes left. The page reloads itself, so nothing animates.
page() {
  local colour="#b00020" title="BENCHMARK IN PROGRESS — DO NOT TOUCH" reload='<meta http-equiv="refresh" content="30">'
  if [ "$1" = done ]; then colour="#0a7d33" title="DONE — SAFE TO USE" reload=""; fi
  if [ "$1" = failed ]; then colour="#8a5a00" title="STOPPED — SAFE TO USE" reload=""; fi
  local ends=$(( $(date +%s) + $3 * 60 ))
  cat > "$PAGE" <<HTML
<!doctype html><meta charset="utf-8">$reload<title>Cadence benchmark</title>
<body style="margin:0;height:100vh;display:flex;flex-direction:column;align-items:center;justify-content:center;background:$colour;color:#fff;font:600 32px -apple-system,sans-serif;text-align:center">
<h1 style="font-size:56px">$title</h1><p>$2</p><p id="left" style="font-size:96px;margin:0"></p>
<script>
if ("$1" === "running") {
  const show = () => {
    const m = Math.max(0, Math.round(($ends - Date.now() / 1000) / 60));
    document.getElementById("left").textContent = m ? "about " + Math.floor(m / 60) + " h " + (m % 60) + " min left" : "finishing";
  };
  show(); setInterval(show, 15000);
}
</script>
HTML
}

get() { # URL FILE SHA256
  [ -f "$2" ] || { echo "Downloading $(basename "$2")"; curl -fL --retry 3 -o "$2.part" "$1" && mv "$2.part" "$2"; } || die "download failed: $1"
  echo "$3  $2" | shasum -a 256 -c - >/dev/null || die "$2 is not the expected file. Delete it and run again"
}

say "Getting the code"
[ -d "$REPO/.git" ] || git clone -q https://github.com/koryei/Cadence "$REPO" || die "clone failed"
cd "$REPO" || die "no code folder"
git fetch -q origin && git checkout -q --detach "$COMMIT" || die "could not get $COMMIT"

say "Getting the compiler and the two models"
mkdir -p vendor/downloads vendor/blood-0.0.22 models
get https://github.com/anomalyco/blood/releases/download/v0.0.22/blood-0.0.22-macos-arm64.tar.gz \
  vendor/downloads/blood-0.0.22-macos-arm64.tar.gz c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4
[ -x vendor/blood-0.0.22/blood ] || tar -xzf vendor/downloads/blood-0.0.22-macos-arm64.tar.gz -C vendor/blood-0.0.22
get https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-turbo-q8_0.bin \
  models/ggml-large-v3-turbo-q8_0.bin 317eb69c11673c9de1e1f0d459b253999804ec71ac4c23c17ecf5fbe24e259a1
get https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en.bin \
  models/ggml-base.en.bin a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002

say "Building the engine, the clips, the benchmark and the app"
engine/build.sh --blood vendor/blood-0.0.22/blood || die "the engine did not build"
bench/scripts/setup_perf.sh || die "the clips could not be prepared"
swift build --package-path bench -c release || die "the benchmark did not build"
ENGINE="$REPO/build/engine/whisper_blood"
scripts/build_app.sh --engine "$ENGINE" --test-app --version 2.0.0 --output "$W/app" || die "the app did not build"

{ echo "commit $COMMIT"; sw_vers; sysctl -n machdep.cpu.brand_string hw.model hw.memsize; } > "$OUT/machine.txt"

# Idle memory first, while someone is still at the keyboard to close the setup window.
say "Measuring idle memory"
IDLE="$W/idle-home"
MODELS="$IDLE/Library/Application Support/Cadence/Models"
mkdir -p "$MODELS" && cp -c models/ggml-large-v3-turbo-q8_0.bin "$MODELS/" 2>/dev/null
APP_BINARY="$(find "$W/app/Cadence Test.app/Contents/MacOS" -type f | head -1)"
CFFIXED_USER_HOME="$IDLE" "$APP_BINARY" > "$OUT/idle-app.log" 2>&1 &
APP=$!
echo
echo ">>> Cadence Test is opening. Close its setup window (do not grant anything), then press Return here."
if read -r -t 600; then echo "setup window: closed by hand" >> "$OUT/idle.txt"; else echo "setup window: may have been open" >> "$OUT/idle.txt"; fi
sleep 120
footprint -p "$APP" >> "$OUT/idle.txt" 2>&1 || say "idle memory could not be read"
kill "$APP" 2>/dev/null; wait "$APP" 2>/dev/null

LEFT=$(( PASSES * 89 ))
page running "Starting" "$LEFT"
if [ -d "/Applications/Google Chrome.app" ]; then
  open -na "Google Chrome" --args --kiosk --no-first-run --user-data-dir="$W/chrome" "file://$PAGE"
else
  open -a Safari "$PAGE"
  echo ">>> Press Control-Command-F to make the status page full screen."
fi
sleep 20

for pass in $(seq 1 $PASSES); do
  started=$(date +%s)
  for mode in "Ultra Fast:ggml-base.en.bin:ultrafast" "Default:ggml-large-v3-turbo-q8_0.bin:default"; do
    IFS=: read -r name model short <<< "$mode"
    for step in "Latency and memory:resampling,cold,speed,bursts:speed" "Accuracy:accuracy:accuracy"; do
      IFS=: read -r label parts kind <<< "$step"
      say "Pass $pass/$PASSES — $name $label"
      page running "Pass $pass/$PASSES — $name $label" "$LEFT"
      before=$(date +%s)
      bench/.build/release/PerfBench full --engine "$ENGINE" --model "models/$model" --parts "$parts" \
        --output "$OUT/pass$pass-$short-$kind" >> "$OUT/pass$pass-$short-$kind.log" 2>&1 ||
        { say "FAILED: pass $pass $name $label"; FAILED=$((FAILED + 1)); }
      spent=$(( ($(date +%s) - before) / 60 ))
      LEFT=$(( LEFT > spent ? LEFT - spent : 0 ))
    done
  done
  # A finished pass says how long the others will take.
  LEFT=$(( (PASSES - pass) * ($(date +%s) - started) / 60 ))
done

say "Finished with $FAILED failed steps"
ZIP="$HOME/Desktop/cadence-m4pro-results.zip"
rm -f "$ZIP"
(cd "$W" && zip -qr "$ZIP" results)
if [ "$FAILED" = 0 ]; then page done "All $PASSES passes finished. Results are on the Desktop. Quit this window with Command-Q." 0
else page failed "$FAILED steps failed. Results so far are on the Desktop. Quit this window with Command-Q." 0; fi
echo "Results: $ZIP"
