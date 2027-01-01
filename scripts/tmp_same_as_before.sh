#!/bin/bash
# TEMPORARY, removed before review: is the engine the same as before for the English models?
set -euo pipefail
d="$1"; mkdir -p "$d/b"; cd "$(dirname "$0")/.."
base=https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1
curl -fL -sS -o "$d/b.tgz" https://github.com/anomalyco/blood/releases/download/v0.0.22/blood-0.0.22-macos-arm64.tar.gz
echo "c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4  $d/b.tgz" | shasum -a 256 -c -
tar -xzf "$d/b.tgz" -C "$d/b"
for m in tiny.en base.en; do curl -fL -sS -o "$d/$m.bin" "$base/ggml-$m.bin"; done
curl -fL -sS -o "$d/jfk.wav" https://raw.githubusercontent.com/ggml-org/whisper.cpp/96ec4d9823e9d0211944172da35f9f29134af990/samples/jfk.wav
engine/build.sh --blood "$d/b/blood"; cp build/engine/whisper_blood "$d/new"
mkdir "$d/held"; mv engine/patches/001[12]-* "$d/held/"
engine/build.sh --blood "$d/b/blood"; cp build/engine/whisper_blood "$d/old"
mv "$d"/held/* engine/patches/
python3 - "$d" <<'PY'
import array, json, subprocess, sys, wave
d = sys.argv[1]; r = 16000
pcm = array.array("h", wave.open(d + "/jfk.wav").readframes(10**9))
cuts = {"whole": pcm, "opening": pcm[:3*r], "one": pcm[:r], "end": pcm[int(7.5*r):], "quiet": array.array("h", (v//10 for v in pcm)),
        "windows": pcm*3, "sections": pcm*9, "silence": array.array("h", [0]*(2*r))}
bad = 0
for m in ("tiny.en", "base.en"):
    for name, part in cuts.items():
        with wave.open(d + "/c.wav", "wb") as w:
            w.setparams((1, 2, r, 0, "NONE", "")); w.writeframes(part.tobytes())
        got = []
        for e in ("old", "new"):
            j = json.loads(subprocess.run([f"{d}/{e}", "transcribe", f"{d}/{m}.bin", d + "/c.wav", "--json"], capture_output=True, check=True).stdout)
            t = j.pop("timings"); got.append(j)
        same = got[0] == got[1]; bad += not same
        print(m, name, "identical" if same else "DIFFERENT", len(got[0]["windows"]), "windows", sum(len(w["tokens"]) for w in got[0]["windows"]), "tokens", flush=True)
    files = []
    for e in ("old", "new"):
        subprocess.run([f"{d}/{e}", "prepare", f"{d}/{m}.bin", f"{d}/{e}.prepared"], check=True); files.append(open(f"{d}/{e}.prepared", "rb").read())
    same = files[0] == files[1]; bad += not same
    print(m, "prepared file", "identical" if same else "DIFFERENT", len(files[0]), "bytes", flush=True)
import statistics, time
for mode in ("copied", "mapped"):
    t = {"old": [], "new": []}
    for k in range(25):
        for e in (("old", "new") if k % 2 else ("new", "old")):
            a = time.perf_counter()
            q = subprocess.Popen([f"{d}/{e}", "session", f"{d}/base.en.bin"] + ([f"{d}/{e}.prepared"] if mode == "mapped" else []), stdin=subprocess.PIPE, stdout=subprocess.PIPE)
            q.stdout.readline(); b = time.perf_counter(); q.stdin.close(); q.wait()
            if k >= 5: t[e].append(1000 * (b - a))
    print("ready after, base.en", mode, {e: f"median {statistics.median(v):.1f} ms, range {min(v):.1f} to {max(v):.1f}" for e, v in t.items()}, flush=True)
sys.exit(bool(bad))
PY
