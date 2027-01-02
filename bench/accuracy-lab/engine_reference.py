"""Writes down what the engine should hear with large-v3-turbo, for engine/test_turbo.py.

    engine_reference.py MODEL JFK_WAV OUT.json

It runs the CPU port on pieces of one public-domain speech, both ways: with all 30 seconds
encoded, and with only the real sound. Run it again only if the port or the pieces change.

MODEL must hold 16-bit weights. Use the 8-bit file turned into 16 bits (see
bench/scripts/unquantize.py), because CI runs the engine with the 8-bit one.
"""
import json
import pathlib
import sys

import numpy as np
import torch

import whisper_ref as ref

# Seconds of the speech, how loud, and how often in a row. The last one needs two windows.
PIECES = [
    {"name": "whole", "start": 0, "end": 11, "gain": 1, "times": 1},
    {"name": "opening", "start": 0, "end": 3, "gain": 1, "times": 1},
    {"name": "ending", "start": 7.5, "end": 11, "gain": 1, "times": 1},
    {"name": "quiet", "start": 0, "end": 11, "gain": 0.1, "times": 1},
    {"name": "three times", "start": 0, "end": 11, "gain": 1, "times": 3},
]


def cut(pcm, piece):
    """The same samples that engine/test_turbo.py writes into its WAV files."""
    part = pcm[int(piece["start"] * ref.RATE):int(piece["end"] * ref.RATE)]
    return np.tile((part * piece["gain"]).astype("<i2"), piece["times"])


def windows(model, pcm, learned):
    """Every window as `whisper_blood transcribe --json` reports it. `learned` is None for full windows."""
    mel, _ = model.mel(pcm, level=learned is not None)
    options = ref.Options(real=learned is not None)
    seek, out = 0, []
    while seek < len(mel):
        part = mel[seek:seek + ref.FULL_FRAMES]
        ctx = options.context(len(part))
        sound = model.encode_real(part, ctx, learned) if learned else model.encode(part, 0.0, ctx)
        found, = ref.decode(model, [sound], options, [options.last_start(len(part), model.pieces)])
        _, move = ref.apply_window(found.tokens, found.logprob, found.no_speech, len(part), model.pieces.ts_begin)
        out.append({"first_frame": seek, "tokens": found.tokens, "avg_logprob": round(found.logprob, 4),
                    "no_speech": round(found.no_speech, 4), "text": model.text(found.tokens).decode()})
        seek += move
    return out


def main():
    model_path, speech, out = map(pathlib.Path, sys.argv[1:])
    torch.set_grad_enabled(False)
    torch.set_num_threads(6)
    model = ref.Model(model_path)
    learned = model.learn_silence()
    pcm = ref.read_wav(speech)
    pieces = [{**piece, "real": windows(model, cut(pcm, piece), learned), "full": windows(model, cut(pcm, piece), None)}
              for piece in PIECES]
    lines = ",\n".join(json.dumps(piece) for piece in pieces)
    out.write_text('{"made_by": "bench/accuracy-lab/engine_reference.py", "model": "%s", "pieces": [\n%s\n]}\n' % (model_path.name, lines))


if __name__ == "__main__":
    main()
