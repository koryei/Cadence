# The word marker: a trial

A small model that reads a transcript and marks each word *keep* or *leave out*. It cannot add,
change or reorder a word. This folder is an experiment. **It is not in the app**, and it runs on
an ordinary computer's processor, not on a Mac's graphics chip.

It sees the text straight from the speech engine, before numbers are written as figures.

## The guard decides, not the model

The model only says how sure it is about each word. [`guard.py`](guard.py) makes the decision,
and every rule in it can only *keep* a word:

- Unless the model is surer than the threshold, the word stays.
- "not", "never", "only", "unless", "except", "hardly", every "...n't" and similar words
  (`PROTECTED` in [`ceiling.py`](../voicearena/ceiling.py)) always stay.
- **A spoken correction goes as a pair or not at all.** "No wait", "sorry", "I mean", "actually"
  and similar phrases go only together with the abandoned words just before them, and only when
  something is said in their place. "Meet at seven, no wait, eight" may become "Meet at eight",
  never "Meet at seven, eight" or "Meet at no wait, eight". A plain "no" always stays.
- A correction that points back stays: in "the red one, or rather both", "both" needs the rest.
- Words that are talked about stay: "type the word sorry", "a man says um".
- Apart from "um", "uh" and words said again straight away, nothing next to a protected word
  goes. Otherwise a "not" could end up attached to the wrong thing.
- A text never disappears completely.

This does not catch everything. Dropping an ordinary word, such as a name from a list, can also
change what a sentence means, and only the model's judgement prevents that.

## Files

| File | What it does |
|---|---|
| `guard.py` | The rules above. Needs no model and no packages |
| `paragraphs.txt` | Invented dictations of several sentences, clean. Those after `== valid` only help choose the threshold |
| `rambling.py` | Adds the stumbles of real speech to clean text, and knows which words it added |
| `frames.py` | Invented single sentences, with the words to leave out in [square brackets] |
| `data.py` | Builds the training examples, and leaves out anything that shares text with an evaluation clip |
| `model.py`, `train.py` | Loads and trains the model |
| `mark.py` | Runs the model and the guard over transcripts, and times them |
| `evaluate.py` | Precision and recall on known answers, the threshold, and mistakes on the trick sentences |
| `adversarial.txt`, `adversarial_long.txt` | Invented sentences written to trick the model. Never used for training |
| `clips.py` | Scores Voice Arena transcripts before and after. Prints numbers, never text |

## Training data

Every source allows commercial use and changes, with no share-alike terms. AMI must be credited wherever
a model trained on it is shipped.

| Source | Licence | What it gives |
|---|---|---|
| [AMI Meeting Corpus](https://groups.inf.ed.ac.uk/ami/corpus/), manual annotations 1.6.2 | [CC BY 4.0](https://groups.inf.ed.ac.uk/ami/corpus/license.shtml) | Real people talking without a script, each stumble marked by hand. 28 meetings train, 12 with other speakers help choose the threshold |
| [OpenAssistant oasst1](https://huggingface.co/datasets/OpenAssistant/oasst1) | Apache-2.0 | English messages written by volunteers; `rambling.py` adds the stumbles. Their messages only, not the answers |
| Invented text | Ours | `paragraphs.txt`, `frames.py`, and an earlier generator kept outside this repository |

AMI's licence page also shows an older non-commercial licence further down. The corpus's own
`LICENCE.txt`, in the 1.6.2 download used here, is CC BY 4.0.

**Two sources of the first version are no longer used**, because what they are built on has other terms
than their own label. DisfluencySpeech takes its wording from the Switchboard corpus, which has its own
licence. Disfl-QA is CC BY 4.0, but its questions come from SQuAD 2.0, which is CC BY-SA 4.0. The model is
trained from the base model again, not from anything that saw either.

The base model is [`google/electra-small-discriminator`](https://huggingface.co/google/electra-small-discriminator),
Apache-2.0. The Voice Arena clips are never used for training or for choosing a setting. Results
on them are private and are not written here.

## Run it

`train.py`, `mark.py` and `evaluate.py` need `torch` and `transformers`. Keep data and models
outside git.

```sh
python3 bench/tagger/test_guard.py       # the hard rules; no packages needed
python3 bench/tagger/test_tagger.py      # data and scoring; no packages needed

python bench/tagger/data.py DATA --ami DIR --oasst FILE --invented-scripts DIR --never MANIFEST
python bench/tagger/train.py DATA BASE_MODEL OUT
python bench/tagger/evaluate.py OUT --pairs DATA/valid.jsonl    # also picks the threshold
python bench/tagger/evaluate.py OUT --adversarial --show THRESHOLD
```

The threshold is picked by a rule written down in `evaluate.py` before any model was scored: a wrongly
dropped word costs three times what a rightly dropped one wins.

## How well it works

Threshold 0.85, guard on. Public and invented text only.

| Test | Precision | Recall | Texts harmed |
|---|---:|---:|---:|
| AMI meetings, speakers not trained on | 95.6% | 70.2% | 149 of 619 |
| `adversarial.txt` | 98.4% | 92.4% | 1 of 112 |
| `adversarial_long.txt` | 86.2% | 90.8% | 4 of 53 |

**It is not ready for the app.** It can still take a list for a restarted sentence: "ask Ines, ask Ravi, ask
anyone" lost "Ines". The guard cannot see that mistake.

It is 54 MB. On an Intel i5-14500 under Linux it takes about 53 ms for a typical dictation on one thread,
and 23 ms on four. It has not been timed on a Mac.
