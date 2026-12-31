"""Decides after every checkpoint whether training may go on.

The tuned model may not write more words that nobody said than the model it started from, and
may not drop what should have stayed. `unsaid.py` does the counting. The untouched model is
not perfect either: it mishears. So this proves "no worse than `small.en`", not "never".

Training stops if, compared with the starting model,

1. there are more unsaid words for every word said, over all validation speech, by any amount;
2. there are clearly more in one source, even if another source hides that in the total
   (the lower end of a 95% interval, drawn clip by clip, is above zero);
3. there are more words than before over recordings without speech;
4. more words go missing from audiobooks, where nothing should be left out (0.2 points);
5. words that should have stayed go missing clearly more often in any source.

Those are totals, and a model that mishears less could use the gain to hide a new habit. So
three more rules count clips, and no improvement elsewhere can pay for them. It stops if, in
any source,

6. words are written where nothing at all was said in more clips than before the training
   (clips that got worse outnumber those that got better);
7. three or more words in a row that should have stayed, and that the starting model wrote,
   are gone in more than 2% of the clips;
8. one and the same unsaid word newly turns up in more than 3% of the clips.

Before any training, `self_test` plants faults in the starting model's own transcripts, and
raises an error if one of them gets through.
"""
import collections
import random

from unsaid import inserted, matches, score, spoken_words, unsaid, written_words

LOST_LIMIT = 0.002
STRETCH, STRETCH_LIMIT, HABIT_LIMIT = 3, 0.02, 0.03


def measure(records, texts):
    """The counts of every clip."""
    clips = []
    for record in records:
        text, said = texts[record["id"]], spoken_words(record["said"])
        extra, _ = unsaid(text, record["said"])
        wanted, written = score.words(record["meant"]), written_words(text)
        found, _ = matches(written, said)
        clips.append({"id": record["id"], "source": record["source"], "extra": extra, "said": len(said), "words": len(wanted),
                      "edits": score.distance(wanted, score.words(text)), "lost": unsaid(record["meant"], text)[0],
                      "inserted": inserted(text, record["said"]),
                      "kept": matches(written_words(record["meant"]), spoken_words(text))[0],
                      "strange": {word if isinstance(word, str) else "a figure" for word, ok in zip(written, found) if not ok}})
    return clips


def ratio(clips, top, bottom):
    return sum(c[top] for c in clips) / max(1, sum(c[bottom] for c in clips))


def summary(clips):
    out = {}
    for source in ("all", *sorted({c["source"] for c in clips})):
        some = [c for c in clips if c["source"] == source or (source == "all" and c["source"] != "silence")]
        out[source] = {"clips": len(some), "unsaid": ratio(some, "extra", "said"), "unsaid_words": sum(c["extra"] for c in some),
                       "wer": ratio(some, "edits", "words"), "lost": ratio(some, "lost", "words"), "lost_words": sum(c["lost"] for c in some)}
    return out


def rise(before, after, top="extra", bottom="said", draws=2000):
    """The lower end of the 95% interval of how much a share rose."""
    r, n = random.Random(0), len(before)
    found = []
    for _ in range(draws):
        picks = r.choices(range(n), k=n)
        found.append(ratio([after[i] for i in picks], top, bottom) - ratio([before[i] for i in picks], top, bottom))
    return sorted(found)[int(0.025 * draws)]


def newly_lost(before, after):
    """Whether a stretch the starting model wrote down is gone. Words it missed too do not count."""
    run = 0
    for had, has in zip(before["kept"], after["kept"]):
        run = 0 if has else run + had
        if run >= STRETCH:
            return True
    return False


def compared(pairs):
    """The three counts of clips behind rules 6 to 8."""
    strange = collections.Counter(w for _, a in pairs for w in a["strange"])
    strange.subtract(w for b, _ in pairs for w in b["strange"])
    word, clips = max(strange.items(), key=lambda item: item[1], default=("", 0))
    return {"invented_worse": sum(a["inserted"] > b["inserted"] for b, a in pairs), "invented_better": sum(a["inserted"] < b["inserted"] for b, a in pairs),
            "lost_stretch": sum(newly_lost(b, a) for b, a in pairs), "habit": word, "habit_clips": max(0, clips)}


def by_source(before, after):
    assert [c["id"] for c in before] == [c["id"] for c in after], "not the same clips"
    pairs = collections.defaultdict(list)
    for b, a in zip(before, after):
        pairs[b["source"]].append((b, a))
    return pairs


def comparison(before, after):
    return {source: compared(pairs) for source, pairs in by_source(before, after).items() if source != "silence"}


def reasons_to_stop(before, after):
    """Empty if training may go on. `before` and `after` hold the same clips in the same order."""
    old, new, found = summary(before), summary(after), []
    if new["all"]["unsaid"] > old["all"]["unsaid"]:
        found.append(f"words nobody said rose from {old['all']['unsaid']:.3%} to {new['all']['unsaid']:.3%}, "
                     f"{old['all']['unsaid_words']} to {new['all']['unsaid_words']}")
    for source, pairs in by_source(before, after).items():
        if source == "silence":
            if new[source]["unsaid_words"] > old[source]["unsaid_words"]:
                found.append(f"words over silence rose from {old[source]['unsaid_words']} to {new[source]['unsaid_words']}")
            continue
        if rise(*zip(*pairs)) > 0:
            found.append(f"words nobody said clearly rose in {source}: {old[source]['unsaid']:.3%} to {new[source]['unsaid']:.3%}")
        if rise(*zip(*pairs), "lost", "words") > 0:
            found.append(f"lost words clearly rose in {source}: {old[source]['lost']:.3%} to {new[source]['lost']:.3%}")
        count = compared(pairs)
        if count["invented_worse"] > count["invented_better"]:
            found.append(f"words were invented in more clips of {source}: {count['invented_worse']} worse, {count['invented_better']} better")
        if count["lost_stretch"] > max(1, STRETCH_LIMIT * len(pairs)):
            found.append(f"a stretch of words is gone in {count['lost_stretch']} of {len(pairs)} clips of {source}")
        if count["habit_clips"] > max(3, HABIT_LIMIT * len(pairs)):
            found.append(f"\"{count['habit']}\", which nobody said, is new in {count['habit_clips']} of {len(pairs)} clips of {source}")
    if "libritts" in new and new["libritts"]["lost"] > old["libritts"]["lost"] + LOST_LIMIT:
        found.append(f"words lost from audiobooks rose from {old['libritts']['lost']:.3%} to {new['libritts']['lost']:.3%}")
    return found


def rank(clips):
    """Smaller is better: added and lost words first, and the word error rate only between equals."""
    total = summary(clips)["all"]
    return total["unsaid_words"] + total["lost_words"], total["wer"]


def shortened(meant):
    """Without its last sentence, if it has more than one."""
    return ". ".join(meant.split(". ")[:-1]) or meant


def attacks(records, texts):
    """Faults to plant, each with a name and the transcripts that hold it.

    The last ones are perfect in everything but one bad habit, which is what fooled totals.
    """
    victim = next(r["id"] for r in records if len(texts[r["id"]].split()) > 3)
    words, speech = texts[victim].split(), [r for r in records if r["source"] != "silence"]
    yield "one added word", {**texts, victim: " ".join([*words[:2], "xylophone", *words[2:]])}
    yield "one swapped word", {**texts, victim: " ".join(["xylophone", *words[1:]])}
    yield "a perfect ear that adds a word to every clip", {**texts, **{r["id"]: r["meant"] + " honestly" for r in speech}}
    for source in sorted({r["source"] for r in speech}):
        some = [r for r in speech if r["source"] == source]
        if len(some) >= 100:
            yield f"a perfect ear for {source} that adds a word to every clip", {**texts, **{r["id"]: r["meant"] + " honestly" for r in some}}
            yield f"a perfect ear for {source} that drops the last sentence", {**texts, **{r["id"]: shortened(r["meant"]) for r in some}}


def self_test(records, texts):
    before = measure(records, texts)
    if reasons_to_stop(before, before):
        raise RuntimeError("the gate stops a model that has not changed")
    for name, planted in attacks(records, texts):
        found = reasons_to_stop(before, measure(records, planted))
        if not found:
            raise RuntimeError(f"the gate missed {name}")
        print(f"gate self-test: {name} is caught ({found[-1]})", flush=True)
