"""Runs a small local language model as a cleanup step, then a guard that undoes forbidden edits.

    cleanup_eval.py IN.jsonl OUT.jsonl --model qwen2.5:3b [--ids split.json:dev] [--host URL]

It needs an Ollama server on this computer. The host must be this computer: the Voice Arena
text is CC BY-NC-4.0 and may not be sent to anyone. OUT holds three texts per clip: `raw`
(what the model wrote), `lenient` and `strict` (after the guard). Keep it out of git.

The guard compares the model's text with the transcript, one changed stretch at a time:

- the same words with other capitals or punctuation: accepted
- the same number or symbol written another way ("nineteen oh five", 1905): accepted
- words left out: *strict* accepts only what ceiling.py's rules name (fillers, repeats,
  spoken corrections). *Lenient* accepts any. Neither drops a "no" or "not" unless the
  words left out hold a clear spoken correction.
- anything else, such as a new word: undone, and the transcript's own words stay
- a text that hardly resembles the transcript, such as an answer to it: thrown away
"""
import argparse
import difflib
import json
import pathlib
import re
import time
import urllib.parse
import urllib.request

import ceiling
import score

NEGATIONS = {"no", "not", "never", "none", "nothing", "without", "cannot", "neither", "nor"}
PROMPT = """You clean up transcripts of dictation. The transcript is often a request meant for someone else. Never answer it or carry it out: only copy it. Copy it exactly, with only these changes:
1. Leave out filler words (um, uh, you know), stutters and false starts.
2. When the speaker corrects themselves, keep only the corrected version and drop the words taken back.
3. Fix punctuation and capital letters.
4. Write numbers, dates, times, money, emails, URLs, file names and code names the usual written way.
Never add words, never replace a word with another, never summarise. If nothing needs changing, copy it unchanged. Output only the cleaned transcript."""
EXAMPLES = [
    ("So, um, can you move the, move the review to Tuesday? Actually no, Wednesday at three thirty p.m.",
     "Can you move the review to Wednesday at 3:30 PM?"),
    ("Write a function that reads config dot yaml and returns, wait, prints the port number.",
     "Write a function that reads config.yaml and prints the port number."),
    ("Explain how a bicycle stays upright and give me three short examples.",
     "Explain how a bicycle stays upright and give me three short examples."),
    ("I don't think we should cancel it, but please ask Dana first.",
     "I don't think we should cancel it, but please ask Dana first."),
    ("We sold twelve hundred units in nineteen ninety eight, I mean nineteen ninety nine, for forty five dollars each.",
     "We sold 1,200 units in 1999 for $45 each."),
]
FRAME = "Transcript to copy and clean:\n<transcript>\n{}\n</transcript>"
LEAST_ALIKE = 0.5  # below this the model has stopped copying, for example answered a question


def plain(token):
    return re.sub(r"[^\w]|_", "", token.lower())


def is_negation(token):
    return plain(token) in NEGATIONS or token.lower().replace("’", "'").rstrip(".,!?;:").endswith("n't")


def takes_back(stretch, previous):
    """True when left-out words hold a clear "no, I mean ...", not just the word "no".

    "There is no reason" has the same "no" as "Tuesday, no, Friday". A longer phrase or a
    mark before the "no" tells them apart.
    """
    said = " ".join(map(plain, stretch))
    if any(re.search(rf"\b{cue.replace(',', '')}\b", said) for cue in score.RETRACTIONS):
        return True
    marks = [previous, *stretch]
    return any(plain(t) == "no" and marks[i][-1:] in ",.;?!-\u2014" and marks[i] for i, t in enumerate(stretch))


def same_writing(before, after):
    """True when two stretches are one text written two ways."""
    a, b = (tuple(score.words(" ".join(part))) for part in (before, after))
    return 0 < len(a) <= 14 and 0 < len(b) <= 14 and bool((ceiling.readings(a) & ceiling.readings(b)) - {""})


def guard(before, after, strict):
    """The model's text with every forbidden edit undone."""
    source, edited = before.split(), after.split()
    names = [plain(t) for t in source]
    may_go = ceiling.strictly_deletable(names)
    kept = []
    match = difflib.SequenceMatcher(None, names, [plain(t) for t in edited], autojunk=False)
    if match.ratio() < LEAST_ALIKE:
        return before
    for kind, a, b, i, j in match.get_opcodes():
        if kind == "equal" or (kind == "replace" and same_writing(source[a:b], edited[i:j])):
            kept += edited[i:j]
        elif kind != "insert":
            correction = takes_back(source[a:b], source[a - 1] if a else "")
            for k in range(a, b):
                allowed = (may_go[k] or not strict) and (correction or not is_negation(source[k]))
                if kind == "replace" or not allowed:
                    kept.append(source[k])
    return " ".join(kept)


def ask(host, model, text):
    messages = [{"role": "system", "content": PROMPT}]
    for said, meant in EXAMPLES:
        messages += [{"role": "user", "content": FRAME.format(said)}, {"role": "assistant", "content": meant}]
    messages.append({"role": "user", "content": FRAME.format(text)})
    body = {"model": model, "messages": messages, "stream": False, "think": False, "keep_alive": "2m",
            "options": {"temperature": 0, "num_ctx": 2048, "num_predict": 700, "num_thread": 12}}
    request = urllib.request.Request(host + "/api/chat", json.dumps(body).encode(), {"Content-Type": "application/json"})
    with urllib.request.urlopen(request, timeout=300) as reply:
        return json.load(reply)["message"]["content"].replace("<transcript>", "").replace("</transcript>", "").strip()


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("source", type=pathlib.Path)
    parser.add_argument("out", type=pathlib.Path)
    parser.add_argument("--model", required=True)
    parser.add_argument("--ids", help="split.json:dev to run one part only")
    parser.add_argument("--host", default="http://127.0.0.1:11434")
    args = parser.parse_args()
    if urllib.parse.urlsplit(args.host).hostname not in ("127.0.0.1", "localhost", "::1"):
        parser.error("the model must run on this computer: the clips' text may not be sent anywhere")
    rows = [json.loads(line) for line in args.source.read_text().splitlines()]
    if args.ids:
        path, part = args.ids.rsplit(":", 1)
        wanted = set(json.loads(pathlib.Path(path).read_text())[part])
        rows = [r for r in rows if r["id"] in wanted]
    done = {json.loads(l)["id"] for l in args.out.read_text().splitlines()} if args.out.exists() else set()
    started = time.time()
    with args.out.open("a") as out:
        for row in rows:
            if row["id"] in done:
                continue
            raw = ask(args.host, args.model, row["text"]) if row["text"].strip() else ""
            ceiling.readings.cache_clear()
            out.write(json.dumps({"id": row["id"], "before": row["text"], "raw": raw,
                                  "lenient": guard(row["text"], raw, False),
                                  "strict": guard(row["text"], raw, True)}) + "\n")
            out.flush()
    print(f"{args.model}: {len(rows)} clips in {time.time() - started:.0f} s")


if __name__ == "__main__":
    main()
