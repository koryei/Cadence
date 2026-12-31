#!/bin/bash
# Measures dictation apps on this Mac, by hand, on the public Voice Arena clips.
# Nothing connects into this Mac and nothing is uploaded by this script. It ends
# with a zip on the Desktop that you can choose to send on.
#
# It installs no apps and changes no settings. It downloads the Cadence source,
# the clips and one Python package into ~/cadence-rival; delete that folder to
# remove them.
#
# The clips are CC BY-NC-4.0: keep them, and the results, out of public places.
set -euo pipefail

WORK="$HOME/cadence-rival"
stop() { echo "STOPPED: $*" >&2; exit 1; }
# Read from the keyboard, so the script also works when piped into bash.
ask() { local answer; read -r -p "$1" answer </dev/tty; echo "$answer"; }

[[ "$(uname -s)" == "Darwin" ]] || stop "this needs a Mac"
xcode-select -p >/dev/null 2>&1 || stop "run: xcode-select --install"
system_profiler SPAudioDataType | grep -q "BlackHole 2ch" ||
  stop "BlackHole 2ch is not installed. Get it from https://existential.audio/blackhole/ (check your employer allows it)"

mkdir -p "$WORK"
[[ -d "$WORK/Cadence" ]] || git clone -q https://github.com/koryei/Cadence "$WORK/Cadence"
cd "$WORK/Cadence"
git fetch -q origin
git checkout -q --detach origin/main
# The clip scripts live on their own branch until that pull request is merged.
[[ -f bench/voicearena/extract.py ]] || git checkout -q --detach origin/bench/voicearena-baseline

echo "== Fetching the clips"
# curl cannot save into a folder that is not there yet.
mkdir -p vendor/voicearena
bash bench/voicearena/setup.sh
[[ -d "$WORK/venv" ]] || /usr/bin/python3 -m venv "$WORK/venv"
"$WORK/venv/bin/pip" install -q pyarrow
"$WORK/venv/bin/python" bench/voicearena/extract.py >/dev/null

echo "== Building the measuring tool (a few minutes the first time)"
swift build --package-path bench -c release --product RivalBench
tool="$PWD/bench/.build/release/RivalBench"

count=$(ask "How many clips per app? All 151 takes about 50 minutes each [151]: ")
count=${count:-151}
[[ "$count" =~ ^[0-9]+$ ]] && ((count >= 3 && count <= 151)) || stop "give a number from 3 to 151"

# Writes the list RivalBench reads: N clips spread evenly, and 3 for a trial.
"$WORK/venv/bin/python" - "$count" <<'PY'
import json, pathlib, sys
source = pathlib.Path("vendor/voicearena")
clips = json.loads((source / "manifest.json").read_text())["clips"]
wanted = int(sys.argv[1])
chosen = [clips[i * len(clips) // wanted] for i in range(wanted)]
for folder, part in (("full", chosen), ("trial", chosen[:3])):
    out = source / folder
    out.mkdir(exist_ok=True)
    (out / "manifest.json").write_text(json.dumps({"clips": [
        {"id": c["id"], "file": str((source / "clips" / (c["id"] + ".wav")).resolve()),
         "reference": c["reference"], "seconds": c["duration_seconds"]} for c in part]}))
PY

cat <<'TEXT'

== Before you go on
  1. Give Terminal Accessibility and Microphone access (System Settings > Privacy & Security).
  2. In each dictation app, set the microphone to "system default".
  3. In TextEdit, turn off autocorrect, smart quotes and smart dashes.
  4. While a run is going, do not touch the keyboard or mouse.
TEXT

results="$WORK/results-$(date +%Y%m%d-%H%M)"
mkdir -p "$results"

# run_app NAME ID
run_app() {
  local name=$1 id=$2 hotkey style version
  hotkey=$(ask "
$name: its dictation hotkey, e.g. fn, right-option, cmd+shift+d (empty to skip): ")
  [[ -n "$hotkey" ]] || return 0
  style=$(ask "  hold the key while speaking, or toggle on and off? [hold]: ")
  version=$(ask "  its version, from the app's About window: ")

  # The text lands in TextEdit, so TextEdit is what the tool watches. That makes
  # the report's memory and version columns TextEdit's, not the dictation app's.
  "$WORK/venv/bin/python" - "$name" "$id" "$hotkey" "${style:-hold}" "$version" >"$results/$id.config.json" <<'PY'
import json, sys
name, ident, hotkey, style, version = sys.argv[1:]
print(json.dumps({"device": "BlackHole 2ch", "timeout_seconds": 10, "settle_seconds": 1, "apps": [{
    "id": ident, "name": f"{name} {version} (typing into TextEdit)", "version": version,
    "bundleIdentifier": "com.apple.TextEdit", "processing": "cloud" if ident == "wispr" else "local",
    "network": "work laptop, connection not recorded", "hotkey": hotkey, "style": style}]}))
PY

  local set
  for set in trial full; do
    ask "  Open $name, then press Return to start the $set run. " >/dev/null
    : >"$results/field.txt"
    open -a TextEdit "$results/field.txt"
    sleep 4
    "$tool" --config "$results/$id.config.json" --clips "vendor/voicearena/$set" \
      --output "$results/$id-$set" || echo "  The $set run for $name failed; see the message above."
    if [[ $set == trial ]]; then
      [[ "$(ask "  Did text appear in TextEdit for the 3 clips? [y/N]: ")" == y ]] || return 0
    fi
  done
}

run_app "Wispr Flow" wispr
run_app "Superwhisper" superwhisper
run_app "FluidVoice" fluidvoice
run_app "Cadence" cadence

zip="$HOME/Desktop/cadence-rival-results.zip"
rm -f "$zip"
(cd "$results" && zip -q "$zip" ./*.md ./*.json) || stop "there are no results to pack"
echo "Done. Results: $zip (the memory columns are TextEdit's; ignore them)"
