"""Runs train.py on one rented GPU at Modal, with a hard limit on what it may cost.

    modal volume create cadence-finetune
    modal volume put cadence-finetune vendor/finetune/windows /windows
    modal volume put cadence-finetune models/ggml-small.en.bin /ggml-small.en.bin
    modal volume put cadence-finetune models/ggml-small.en-q8_0.bin /ggml-small.en-q8_0.bin
    modal run bench/finetune/modal_app.py --name trial --steps 40 --every 20 --validate 20
    modal run --detach bench/finetune/modal_app.py --name pilot
    modal volume get cadence-finetune /runs/pilot OUTPUT-FOLDER
    modal volume delete cadence-finetune

Four things keep the cost down, and each works without the others:

1. The launcher takes the higher of what Modal says has been spent and its own ledger, adds the
   most this run could cost, and refuses to start if that is over the cap. Modal's figure can
   lag. The ledger holds a run at its highest possible cost until it has answered.
2. Modal ends the run after TIMEOUT, whatever it is doing.
3. Training stops by itself when its own clock says the budget is used.
4. There is one machine at most and no retry. A run that Modal moves to another machine does
   not start over: it sees its old folder and ends.

No recording or text of the Voice Arena set is sent. Modal's volume is deleted afterwards.
"""
import json
import pathlib
import re
import subprocess
import sys
import time

import modal

CAP = 15.00                      # dollars, for everything together: the owner's limit
CORES, MEMORY_GIB = 4, 24
DOLLARS_PER_HOUR = 0.99 + CORES * 0.0473 + MEMORY_GIB * 0.008  # `modal billing rates`, 2026-12-31: A10G, processor, memory
TIMEOUT = 100 * 60               # seconds
LEDGER = pathlib.Path(__file__).resolve().parent / "../../vendor/finetune/ledger.json"  # not in git
STARTUP = 10 * 60                # the longest a machine may take to get ready, counted as paid

app = modal.App("cadence-finetune-pilot")
volume = modal.Volume.from_name("cadence-finetune")
image = modal.Image.debian_slim(python_version="3.12").pip_install("torch==2.9.0", "numpy==2.3.4")
if modal.is_local():
    bench = pathlib.Path(__file__).resolve().parents[1]
    image = image.add_local_dir(bench / "finetune", "/bench/finetune", ignore=["__pycache__"])
    image = image.add_local_file(bench / "accuracy-lab/whisper_ref.py", "/bench/accuracy-lab/whisper_ref.py")
    image = image.add_local_file(bench / "voicearena/score.py", "/bench/voicearena/score.py")
    words = "Sources/BenchCore/Resources/spelling-variants.txt"
    image = image.add_local_file(bench / words, f"/bench/{words}")


@app.function(image=image, gpu="A10G", cpu=(CORES, CORES), memory=(MEMORY_GIB * 1024, MEMORY_GIB * 1024), volumes={"/data": volume},
              timeout=TIMEOUT, startup_timeout=STARTUP, retries=0, max_containers=1, single_use_containers=True)
def pilot(name: str, options: list[str], dollars: float):
    import shutil
    began = time.time()
    sys.path.insert(0, "/bench/finetune")
    import train
    out = pathlib.Path("/data/runs") / name
    if out.exists():
        return {"refused": f"{out} exists already, so this is a restart. Choose another name."}
    out.mkdir(parents=True)
    volume.commit()
    # The machine's own disk is quicker to read in small pieces than the volume.
    shutil.copytree("/data/windows", "/tmp/windows")
    args = train.arguments(["--model", "/data/ggml-small.en.bin", "--template", "/data/ggml-small.en-q8_0.bin",
                            "--data", "/tmp/windows", "--out", str(out), "--dollars", str(dollars), *options])
    result = train.train(args, spent=lambda: (time.time() - began) / 3600 * DOLLARS_PER_HOUR, saved=volume.commit)
    return {**result, "minutes": round((time.time() - began) / 60, 1)}


def already_spent():
    """What Modal says this workspace has used this month, before any free credit."""
    command = [str(pathlib.Path(sys.executable).with_name("modal")), "billing", "summary"]
    answer = subprocess.run(command, capture_output=True, text=True, check=True).stdout
    found = re.search(r"Metered Cost:\s*\$?([\d.,]+)", answer)
    if not found:
        raise SystemExit("Modal's billing summary could not be read, so nothing was started")
    return float(found[1].replace(",", ""))


def ledger(change=None):
    """What our own book says, in dollars, after adding or correcting one run."""
    book = json.loads(LEDGER.read_text()) if LEDGER.exists() else {}
    if change:
        book |= change
        LEDGER.parent.mkdir(parents=True, exist_ok=True)
        LEDGER.write_text(json.dumps(book, indent=1))
    return sum(book.values())


@app.local_entrypoint()
def main(name: str, steps: int = 900, every: int = 150, validate: int = 240, batch: int = 16, dollars: float = 2.0, lr: float = 1e-4, gentle: bool = False, encoder: bool = False):
    spent = max(already_spent(), ledger())
    worst = (TIMEOUT + STARTUP) / 3600 * DOLLARS_PER_HOUR
    print(f"spent ${spent:.2f}, this run at most ${worst:.2f}, cap ${CAP:.2f}")
    if spent + worst > CAP:
        raise SystemExit("This could go over the cap, so it was not started")
    ledger({name: worst})
    options = ["--steps", str(steps), "--every", str(every), "--validate", str(validate), "--batch", str(batch), "--lr", str(lr), *["--gentle"] * gentle, *["--encoder"] * encoder]
    result = pilot.remote(name, options, dollars)
    if "minutes" in result:  # half as much again, for the time before and after our own clock
        ledger({name: min(worst, 1.5 * result["minutes"] / 60 * DOLLARS_PER_HOUR + 0.05)})
    print(result)
