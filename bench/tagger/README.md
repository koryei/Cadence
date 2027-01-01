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
- "no" goes only inside a spoken correction such as "no wait", with the words it takes back.
- Apart from "um" and "uh", nothing next to one of those words goes. Otherwise a "not" could end
  up attached to the wrong thing.
- A text never disappears completely.

This does not catch everything. Dropping an ordinary word, such as a name from a list, can also
change what a sentence means, and only the model's judgement prevents that.

## Files

| File | What it does |
|---|---|
| `guard.py` | The rules above. Needs no model and no packages |
| `frames.py` | Invented training sentences, with the words to leave out in [square brackets] |
| `data.py` | Builds the training examples from public and invented sentences |
| `model.py`, `train.py` | Loads and trains the model |
| `mark.py` | Runs the model and the guard over transcripts, and times them |
| `evaluate.py` | Precision and recall on known answers, and mistakes on the trick sentences |
| `adversarial.txt` | Invented sentences written to trick the model. Never used for training |
| `clips.py` | Scores Voice Arena transcripts before and after. Prints numbers, never text |

## Training data

| Source | Licence | Note |
|---|---|---|
| [Disfl-QA](https://github.com/google-research-datasets/disfl-qa) | CC BY 4.0 | Needs credit. Built on SQuAD 2.0 questions |
| [DisfluencySpeech](https://huggingface.co/datasets/amaai-lab/DisfluencySpeech) | Tagged Apache-2.0 | **Unsettled**: the wording comes from the Switchboard corpus, which has its own licence. `--without disfluency-speech` leaves it out |
| Invented sentences | Ours | `frames.py`, and an earlier generator kept outside this repository |

The base model is [`google/electra-small-discriminator`](https://huggingface.co/google/electra-small-discriminator),
Apache-2.0. The Voice Arena clips are never used for training or for choosing a setting. Results
on them are private and are not written here.

## Run it

`train.py`, `mark.py` and `evaluate.py` need `torch` and `transformers`. Keep data and models
outside git.

```sh
python3 bench/tagger/test_guard.py       # the hard rules; no packages needed
python3 bench/tagger/test_tagger.py      # data and scoring; no packages needed

python bench/tagger/data.py DATA --disfl-qa DIR --disfluency-speech DIR --invented-scripts DIR
python bench/tagger/train.py DATA BASE_MODEL OUT --without disfluency-speech
python bench/tagger/evaluate.py OUT --pairs DATA/valid.jsonl
python bench/tagger/evaluate.py OUT --adversarial --show 0.98
```
