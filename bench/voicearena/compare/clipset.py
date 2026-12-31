"""The clips a model is run on, and the file each run writes.

Both lists the project has are read the same way: the Voice Arena manifest that
`extract.py` writes, and `bench/clips/accuracy.json`, the 504 LibriSpeech clips.
"""
import json
import pathlib


def load(manifest, clips, split=None):
    """[(id, wav path, reference text)], in the order of the list."""
    listed = json.loads(pathlib.Path(manifest).read_text())["clips"]
    return [(c["id"], pathlib.Path(clips) / f"{c['id']}.wav", c.get("reference") or c["transcript"])
            for c in listed if split is None or c.get("split") == split]


def arguments(parser):
    parser.add_argument("--manifest", type=pathlib.Path, required=True)
    parser.add_argument("--clips", type=pathlib.Path, required=True, help="the folder that holds the WAV files")
    parser.add_argument("--split", help="only clips of this split, such as held-out")
    parser.add_argument("--out", type=pathlib.Path, required=True, help="NAME.jsonl; NAME.meta.json goes beside it")


def save(out, texts, meta):
    """One line per clip, and what made them. Texts stay in vendor/, never in the repository."""
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("".join(json.dumps({"id": clip, "text": text}) + "\n" for clip, text in texts.items()))
    out.with_suffix(".meta.json").write_text(json.dumps(meta, indent=2) + "\n")
