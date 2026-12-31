#!/bin/bash
# Measures one 10WH comparison on the owner's Mac. One job at a time, and never
# while someone is using the Mac. Changes no settings and opens no window.
#
#   bench/10wh/run.sh check                   may a run start now?
#   bench/10wh/run.sh NAME ENGINES OUTPUT [PART]     NAME is one of the cases below
#
# PART is speed or accuracy, to do only half of a long run at a time.
#
# ENGINES holds main, memory, queue, trim and stack, each a built engine.
# OUTPUT is the folder for the results.
set -euo pipefail
cd "$(dirname "$0")/../.."

IDLE_NEEDED=300   # seconds without keyboard, mouse or trackpad

idle_seconds() { ioreg -r -d 1 -k HIDIdleTime | awk '/"HIDIdleTime"/ {print int($NF / 1000000000); exit}'; }

may_start() {
  local idle; idle=$(idle_seconds)
  echo "idle ${idle}s, load $(sysctl -n vm.loadavg), $(pmset -g batt | head -1)"
  pmset -g batt | grep -q "AC Power" || { echo "STOP: not on mains power"; return 1; }
  [ "$idle" -ge "$IDLE_NEEDED" ] || { echo "STOP: someone used the Mac ${idle}s ago"; return 1; }
  if pgrep -x PerfBench >/dev/null || pgrep -f 'whisper_blood.* session ' >/dev/null; then
    echo "STOP: another measurement or a dictation is running"; return 1
  fi
}

[ "${1:-}" = check ] && { may_start; exit; }
[ $# -eq 3 ] || [ $# -eq 4 ] || { sed -n '2,13p' "$0"; exit 2; }
name=$1 part=${4:-} engines=$(cd "$2" && pwd)
mkdir -p "$3"; output=$(cd "$3" && pwd)

# The app has no option for a trimmed window yet, so a tiny script adds it. The
# other side goes through an equal script, so that both start the same way.
wrapper() { # NAME ENGINE [OPTIONS...]
  local file="$output/engine-$1" engine="$engines/$2"; shift 2
  printf '#!/bin/bash\nexec "%s" "$@" %s\n' "$engine" "$*" > "$file"
  chmod +x "$file"; echo "$file"
}

a=$(wrapper main main)
base=models/ggml-base.en.bin small=models/ggml-small.en.bin
model_a=$base model_b=$base
short="--lengths 1.5,5,15"
case "$name" in
  # A minute: does every engine work at all? The quick run uses the tune clips.
  smoke-*) b=$(wrapper "$name" "${name#smoke-}"); mode=quick; what="--parts accuracy --sets clean" ;;
  memory)  b=$(wrapper memory memory); mode=full; what="$short --sets clean,quiet20" ;;
  queue)   b=$(wrapper queue queue); mode=full; what="$short --sets clean,quiet20" ;;
  trim)    b=$(wrapper trim trim --trim-ms 500); mode=full; what="$short --sets clean,quiet20,noise5" ;;
  stack)   b=$(wrapper stack stack --trim-ms 500); mode=full; what="--sets clean,quiet20,noise5" ;;
  untrimmed-stack) b=$(wrapper untrimmed-stack stack); mode=full; what="$short --sets clean,quiet20" ;;
  # The stronger model. Every side after this uses the engine with all changes.
  small)   b=$(wrapper stack stack --trim-ms 500); model_b=$small; mode=full; what="--sets clean,quiet20,noise5" ;;
  untrimmed-small) b=$(wrapper untrimmed-stack stack); model_b=$small; mode=full; what="--sets clean,quiet20,noise5" ;;
  # Accuracy only: expanded models have the speed and memory of small.en itself.
  small-q5|small-q8)
    a=$(wrapper untrimmed-stack stack); b=$a; model_a=$small; mode=accuracy; what="--sets clean,noise5"
    [ "$name" = small-q5 ] && kind=q5_1 || kind=q8_0
    model_b=models/ggml-small.en-$kind-as-fp16.bin ;;
  # The GPU reads the weights from a file in place, instead of from a copy.
  prepared|prepared-small)
    [ "$name" = prepared-small ] && model_a=$small && model_b=$small
    weights="$output/$name.weights"; "$engines/stack" prepare "$model_a" "$weights"
    a=$(wrapper untrimmed-stack stack); b=$(wrapper "$name" stack "$weights"); mode=full; what="$short --sets clean" ;;
  # The decision for 2.0: the changes about to be merged with small.en, against today's app.
  # Everything a full run has. The engines are named directly, because first runs copy them.
  final) a=$engines/main b=$engines/landing model_b=$small; mode=final; what="" ;;
  *) echo "unknown run $name" >&2; exit 2 ;;
esac
result=$name
case "$part" in
  "") parts=speed,bursts,accuracy ;;
  speed) parts=speed,bursts; result=$name-speed ;;
  accuracy) parts=accuracy; result=$name-accuracy ;;
  *) echo "unknown part $part" >&2; exit 2 ;;
esac
if [ "$mode" = final ]; then
  mode=full; [ "$parts" = accuracy ] || parts=cold,$parts; what="--parts $parts"
elif [ "$mode" = full ]; then
  what="--parts $parts --rounds 1 --gaps 100 $what"
elif [ "$mode" = accuracy ]; then
  mode=full; what="--parts accuracy $what"
fi

may_start
started=$(date +%s)
# caffeinate only keeps the Mac from falling asleep until this run ends.
# shellcheck disable=SC2086
caffeinate -i bench/.build/release/PerfBench "$mode" --engine "A=$a" --engine "B=$b" \
  --model "A=$model_a" --model "B=$model_b" --insert none $what --output "$output/$result"
took=$(( $(date +%s) - started ))
if [ "$(idle_seconds)" -lt "$took" ]; then
  echo "DISTURBED: someone used the Mac during this run, so its times are not a result"
fi
python3 bench/10wh/compare.py "$output/$result.json"
