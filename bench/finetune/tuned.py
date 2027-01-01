"""Whisper with a LoRA, on top of the accuracy lab's port of the engine.

A LoRA is a small correction beside each weight matrix. Only the corrections are trained;
the model itself stays as it is. At the end they are added into the weights, so the result
is an ordinary model file.

Normally only the decoder, which writes the words, is trained, because what is wanted is a
change in what gets written down. With `encoder`, the part that hears is trained as well.

The port is reused so that validation decodes by the engine's own rules, with its time
stamps and its way of moving through long recordings.
"""
import contextlib
import pathlib
import sys

import numpy as np
import torch
import torch.nn.functional as F

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "accuracy-lab"))
import ggml_file  # noqa: E402
import whisper_ref as ref  # noqa: E402

RATE = 16000
IGNORE = -100
SILENCE_WEIGHT = 10.0
MOST_TOKENS = ref.SAMPLE_LEN - 4  # the engine stops a window at 224


class Tuned(ref.Model):
    def __init__(self, path, rank=16, device="cpu", encoder=False):
        torch.set_default_device(device)
        super().__init__(path)
        self.mask = self.mask.cpu()  # words are chosen on the processor
        self.on, self.choosing = True, False
        self.scale = 2.0
        self.lora, self.encoder = {}, encoder
        parts = ("decoder.blocks.", "encoder.blocks.") if encoder else ("decoder.blocks.",)
        for name in [n[:-len(".weight")] for n in self.w if n.startswith(parts) and n.endswith(".weight")]:
            if name.endswith("_ln"):
                continue
            rows, columns = self.w[name + ".weight"].shape
            down = torch.empty(rank, columns).normal_(std=1 / rank)
            self.lora[name] = (down.requires_grad_(), torch.zeros(rows, rank).requires_grad_())

    def parameters(self):
        return [p for pair in self.lora.values() for p in pair]

    def linear(self, x, name):
        y = super().linear(x, name)
        if self.on and name in self.lora:
            down, up = self.lora[name]
            y = y + F.linear(F.linear(x, down), up) * self.scale
        return y

    def step(self, *args):
        logits = super().step(*args)
        return logits.cpu() if self.choosing else logits

    def hear(self, pcm):
        """The encoder's result for one window."""
        with torch.set_grad_enabled(self.encoder and torch.is_grad_enabled()):
            return self.encode(self.mel(pcm)[0], 0.0, ref.FULL_CTX)

    # --- Training -------------------------------------------------------------

    def target(self, sentences, cut):
        """What the decoder should write: each sentence between its times, as Whisper was taught.

        A sentence that the window does not hold to its end gets only its start time. The
        engine then begins the next window there, so no word is lost.
        """
        if not sentences and cut is None:
            return [ref.NO_SPEECH, ref.EOT]
        out, last = [], 0
        for start, end, text in sentences:
            begin = max(last, min(round(start * 50), ref.FULL_CTX))
            if not out:
                begin = min(begin, 50)  # the engine allows at most one second before the first word
            last = max(begin + 1, min(round(end * 50), ref.FULL_CTX))
            out += [ref.TS_BEGIN + begin, *self.encode_text(" " + text.strip()), ref.TS_BEGIN + last]
        if cut is not None:
            out.append(ref.TS_BEGIN + max(last, min(round(cut * 50), ref.FULL_CTX)))
        return out + [ref.EOT]

    @staticmethod
    def given(target):
        """What the decoder has seen before each piece it should write.

        For a clip without speech that is a time stamp, and not "no speech": the engine always
        makes the decoder begin with a time stamp, so stopping must be learned from there.
        """
        return [ref.SOT, ref.TS_BEGIN] if target[0] == ref.NO_SPEECH else [ref.SOT, *target[:-1]]

    def loss(self, pcms, targets):
        longest = max(map(len, targets))
        given = torch.tensor([self.given(t) + [ref.EOT] * (longest - len(t)) for t in targets])
        wanted = torch.tensor([t + [IGNORE] * (longest - len(t)) for t in targets])
        cross, allowed = self.cross([self.hear(pcm) for pcm in pcms])
        logits = self.step(given, 0, cross, allowed, [None] * self.dec_layers)
        each = F.cross_entropy(logits.flatten(0, 1), wanted.flatten(), ignore_index=IGNORE, reduction="none")
        # "There is no speech" is two tokens among hundreds, and would hardly be learned.
        weight = torch.tensor([[SILENCE_WEIGHT if t[0] == ref.NO_SPEECH else 1.0] * longest for t in targets]).flatten()
        weight = weight * (wanted.flatten() != IGNORE)
        return (each * weight).sum() / weight.sum()

    # --- Use ------------------------------------------------------------------

    @torch.no_grad()
    def transcribe(self, pcms, batch=16):
        """The text of each recording, window by window like the engine (see lab.py)."""
        self.choosing = True
        states = [{"mel": self.mel(pcm)[0], "seek": 0, "pieces": []} for pcm in pcms]
        try:
            while live := [s for s in states if s["seek"] < len(s["mel"])][:batch]:
                parts = [s["mel"][s["seek"]:s["seek"] + ref.FULL_FRAMES] for s in live]
                results = ref.greedy(self, [self.encode(p, 0.0, ref.FULL_CTX) for p in parts])
                for s, part, result in zip(live, parts, results):
                    pieces, move = ref.apply_window(result.tokens, result.logprob, result.no_speech, len(part))
                    s["pieces"] += pieces
                    s["seek"] += move
        finally:
            self.choosing = False
        texts = [[self.text(p).strip().decode("utf-8", "replace") for p in s["pieces"]] for s in states]
        return ["\n".join(filter(None, lines)) for lines in texts]

    @contextlib.contextmanager
    def replaced_by(self, path):
        """For a while, the model is the one in this file: its rounded weights, without the LoRA."""
        weights, on = self.w, self.on
        self.w = {name: torch.tensor(values).reshape(weights[name].shape) for name, values in ggml_file.read(path).items()}
        self.on = False
        try:
            yield self
        finally:
            self.w, self.on = weights, on

    def state(self):
        return {name: (down.detach().cpu(), up.detach().cpu()) for name, (down, up) in self.lora.items()}

    def merged(self):
        """Every weight with its correction added in, as plain numbers for ggml_file.write."""
        out = {name: w.detach().cpu().numpy() for name, w in self.w.items()}
        for name, (down, up) in self.lora.items():
            out[name + ".weight"] = (self.w[name + ".weight"] + (up @ down) * self.scale).detach().cpu().numpy()
        return out


def load_pcm(path):
    return np.memmap(path, "<i2", "r")
