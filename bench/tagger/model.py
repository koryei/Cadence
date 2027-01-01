"""The word marker: a small reading model with one keep-or-leave-out answer for each word.

A word may be cut into several pieces; its first piece answers for the whole word. Each text
is read once, with no writing, which is what makes it quick.
"""
import pathlib

import torch
from transformers import AutoConfig, AutoModelForTokenClassification, AutoTokenizer

MOST_PIECES = 512


def load(folder):
    config = AutoConfig.from_pretrained(folder, num_labels=2)
    return (AutoTokenizer.from_pretrained(folder),
            AutoModelForTokenClassification.from_pretrained(folder, config=config, dtype=torch.float32))


def encode(tokenizer, batch):
    """The pieces of several texts, and where each word's first piece is."""
    pieces = tokenizer(batch, is_split_into_words=True, return_tensors="pt", padding=True)
    places = []
    for i in range(len(batch)):
        ids, first = pieces.word_ids(i), {}
        for place, word in enumerate(ids):
            if word is not None:
                first.setdefault(word, place)
        places.append(first)
    return pieces, places


@torch.inference_mode()
def chances(tokenizer, model, words):
    """How sure the model is, for each word, that it should be left out. 0 when it cannot say."""
    if not words:
        return []
    pieces, (first,) = encode(tokenizer, [words])
    if pieces["input_ids"].shape[1] > MOST_PIECES:
        return [0.0] * len(words)
    sure = model(**pieces).logits[0].softmax(-1)[:, 1].tolist()
    return [sure[first[i]] if i in first else 0.0 for i in range(len(words))]


def megabytes(folder):
    return sum(f.stat().st_size for f in pathlib.Path(folder).glob("*.safetensors")) / 1e6
