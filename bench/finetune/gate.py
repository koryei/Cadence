"""Decides after every checkpoint whether training may go on.

The rule that matters most: the tuned model may not write more words that nobody said than
the model it started from. `unsaid.py` counts them. Training stops if

1. there are more of them for every word said, over all validation speech, by any amount;
2. it is clearly higher in one source, even if another source hides that in the total
   (the lower end of a 95% interval, drawn clip by clip, is above zero);
3. there are more words than before over recordings without speech;
4. more words go missing from audiobooks, where nothing should be left out (0.2 points);
5. words that should have stayed go missing clearly more often in any source. The word error
   rate does not show this: in a trial it fell while whole sentences disappeared.

Before any training, `self_test` plants one word in one transcript and checks that rule 1
stops the run. If it does not, nothing is trained.
"""
import random

from unsaid import score, unsaid

LOST_LIMIT = 0.002


def measure(records, texts):
    """The counts of every clip, and what they add up to."""
    clips = []
    for record in records:
        text = texts[record["id"]]
        extra, said = unsaid(text, record["said"])
        wanted = score.words(record["meant"])
        clips.append({"id": record["id"], "source": record["source"], "extra": extra, "said": said, "words": len(wanted),
                      "edits": score.distance(wanted, score.words(text)), "lost": unsaid(record["meant"], text)[0]})
    return clips


def ratio(clips, top, bottom):
    return sum(c[top] for c in clips) / max(1, sum(c[bottom] for c in clips))


def summary(clips):
    out = {}
    for source in ("all", *sorted({c["source"] for c in clips})):
        some = [c for c in clips if c["source"] == source or (source == "all" and c["source"] != "silence")]
        out[source] = {"clips": len(some), "unsaid": ratio(some, "extra", "said"), "unsaid_words": sum(c["extra"] for c in some),
                       "wer": ratio(some, "edits", "words"), "lost": ratio(some, "lost", "words")}
    return out


def rise(before, after, top="extra", bottom="said", draws=2000):
    """The lower end of the 95% interval of how much a share rose."""
    r, n = random.Random(0), len(before)
    found = []
    for _ in range(draws):
        picks = r.choices(range(n), k=n)
        found.append(ratio([after[i] for i in picks], top, bottom) - ratio([before[i] for i in picks], top, bottom))
    return sorted(found)[int(0.025 * draws)]


def reasons_to_stop(before, after):
    """Empty if training may go on. `before` and `after` hold the same clips in the same order."""
    assert [c["id"] for c in before] == [c["id"] for c in after], "not the same clips"
    old, new, found = summary(before), summary(after), []
    if new["all"]["unsaid"] > old["all"]["unsaid"]:
        found.append(f"words nobody said rose from {old['all']['unsaid']:.3%} to {new['all']['unsaid']:.3%}, {old['all']['unsaid_words']} to {new['all']['unsaid_words']}")
    for source in new:
        pairs = [(b, a) for b, a in zip(before, after) if b["source"] == source]
        if source == "silence":
            if new[source]["unsaid_words"] > old[source]["unsaid_words"]:
                found.append(f"words over silence rose from {old[source]['unsaid_words']} to {new[source]['unsaid_words']}")
        elif source != "all":
            if rise(*zip(*pairs)) > 0:
                found.append(f"words nobody said clearly rose in {source}: {old[source]['unsaid']:.3%} to {new[source]['unsaid']:.3%}")
            if rise(*zip(*pairs), "lost", "words") > 0:
                found.append(f"lost words clearly rose in {source}: {old[source]['lost']:.3%} to {new[source]['lost']:.3%}")
    if "libritts" in new and new["libritts"]["lost"] > old["libritts"]["lost"] + LOST_LIMIT:
        found.append(f"words lost from audiobooks rose from {old['libritts']['lost']:.3%} to {new['libritts']['lost']:.3%}")
    return found


def self_test(records, texts):
    """Plants one word nobody said, and one swap, and raises an error if either gets through."""
    before = measure(records, texts)
    if reasons_to_stop(before, before):
        raise RuntimeError("the gate stops a model that has not changed")
    victim = next(r["id"] for r in records if len(texts[r["id"]].split()) > 3)
    words = texts[victim].split()
    for name, planted in (("an added word", [*words[:2], "xylophone", *words[2:]]), ("a swapped word", ["xylophone", *words[1:]])):
        found = reasons_to_stop(before, measure(records, {**texts, victim: " ".join(planted)}))
        if not found:
            raise RuntimeError(f"the gate missed {name}")
        print(f"gate self-test: {name} is caught ({found[0]})", flush=True)
