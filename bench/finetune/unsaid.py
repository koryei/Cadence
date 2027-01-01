"""Finds words that a transcript contains but the person never said.

Cadence may leave words out: a false start, an "um", something the person took back. It
may never add or swap one. So leaving out costs nothing here, and every written word must
have a spoken word to stand for it, in the same order.

Writing a spoken number or symbol as a figure is allowed, but only if the value is the
one that was said. "nineteen oh five" may become 1905 and "four point three percent" may
become 4.3%. If "fifteen" becomes 50, that is a word nobody said.
"""
import functools
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "voicearena"))
import score  # noqa: E402

UNITS = {word: value for value, word in enumerate(score.SMALL)} | {"oh": 0, "o": 0}
TENS = {word: 10 * value for value, word in enumerate(score.TENS) if word}
SCALES = {"hundred": 100, "thousand": 1000, "million": 10**6, "billion": 10**9}
# Said inside a number without being a figure themselves.
BETWEEN = {"and", "dollar", "dollars", "cent", "cents", "euro", "euros", "pound", "pounds", "dash", "hyphen", "slash",
           "colon", "to", "percent", "dot", "comma"}
LONGEST_NUMBER = 16  # spoken words that one figure may stand for: enough for a phone number


def singular(word):
    """The number word behind an ordinal or a plural: sixth -> six, nineties -> ninety."""
    if word in score.AS_CARDINAL:
        return score.AS_CARDINAL[word]
    if word.endswith("ies") and word[:-3] + "y" in TENS:
        return word[:-3] + "y"
    return word[:-1] if word.endswith("s") and word[:-1] in {**UNITS, **SCALES} else word


def is_number_word(word):
    word = singular(word)
    return word in UNITS or word in TENS or word in SCALES or word == "point" or word.isdigit()


@functools.lru_cache(maxsize=200_000)
def figures(said):
    """Every way these spoken words can be written in figures, as digits with at most a point."""
    said = [singular(w) for w in said]
    if "point" in said:
        at = said.index("point")
        after = figures(tuple(said[at + 1:]))
        return frozenset(f"{a}.{b}" for a in figures(tuple(said[:at])) or {"0"} for b in after if "." not in b)
    said = [w for w in said if w not in BETWEEN]
    if not said or not all(w in UNITS or w in TENS or w in SCALES or w.isdigit() for w in said):
        return frozenset()
    # As one amount: "one hundred and forty thousand".
    total = group = 0
    for word in said:
        if word == "hundred":
            group = max(group, 1) * 100
        elif word in SCALES:
            total, group = total + max(group, 1) * SCALES[word], 0
        else:
            group += UNITS.get(word, TENS.get(word, 0)) if not word.isdigit() else int(word)
    ways = {str(total + group)}
    # As parts read one after the other: "nineteen oh five", "four thirty", "five five five".
    parts, i = [], 0
    while i < len(said):
        word = said[i]
        if word in SCALES:
            return frozenset(ways | ({"".join(parts[:-1]) + str(int(parts[-1]) * SCALES[word])} if parts and i == len(said) - 1 else set()))
        if word in TENS and i + 1 < len(said) and 0 < UNITS.get(said[i + 1], 0) < 10:
            parts.append(str(TENS[word] + UNITS[said[i + 1]]))
            i += 1
        else:
            parts.append(word if word.isdigit() else str(UNITS.get(word, TENS.get(word))))
        i += 1
    return frozenset(ways | {"".join(parts)})


def written_words(text):
    """The words of a transcript. A figure becomes (its digits, may the point be ignored)."""
    text = text.lower().replace("’", "'")
    text = re.sub(r"\balright\b", "all right", text).replace("per cent", "percent")  # one word, two spellings
    text = re.sub(r"(?<=\d),(?=\d{3})", "", text)
    text = re.sub(r"(\d)(?:st|nd|rd|th|s)\b", r"\1", text)
    text = re.sub(r"\b([ap])\.\s?m\b\.?", r"\1m", text)
    out = []
    for match in re.finditer(r"([$€£]?)(\d+(?:[.:]\d+)*)|[^\W\d_]+(?:'[^\W\d_]+)*", text):
        if not match[2]:
            word = match[0].replace("'", "")
            out.append(score.ABBREVIATIONS.get(word, score.SPELLING.get(word, word)))
        elif match[2].count(".") > 1:  # a version or an address: each part is its own number
            out += [(part, False) for part in match[2].split(".")]
        else:
            out.append((match[2].replace(":", ""), bool(match[1])))
    return out


def spoken_words(text):
    out = []
    for word in written_words(re.sub(r"[-_]", " ", text)):
        word = word if isinstance(word, str) else word[0]
        # "four thirty p m" is p.m. Without a number before it, "a m" is a stammer.
        if word == "m" and len(out) > 1 and out[-1] in ("a", "p") and is_number_word(out[-2]):
            out[-1] += "m"
        else:
            out.append(word)
    return out


def stands_for(figure, said):
    digits, money = figure
    ways = figures(said)
    if digits in ways:
        return True
    # "$4.30" may be said "four thirty" or "four dollars and thirty cents", and "0.5" "point five".
    if "." in digits and (money and digits.replace(".", "") in ways):
        return True
    return digits.rstrip("0").rstrip(".") in ways if digits.endswith(".00") else False


def align(written, said):
    """The cheapest way to find the written words among the said ones, in order.

    Returns the cost table and, for every cell, the step that led to it: (row, column, matched).
    """
    number = [is_number_word(w) or w in BETWEEN for w in said]
    cost, steps = [[0] * (len(said) + 1)], [[(0, j - 1, False) for j in range(len(said) + 1)]]
    for i, word in enumerate(written):
        before, row, how = cost[-1], [i + 1], [(i, 0, False)]
        for j, heard in enumerate(said):
            # In this order, so that a tie prefers a match, then a swap, then leaving a said word out.
            best, step = before[j] + (word != heard), (i, j, word == heard)
            if row[j] < best:
                best, step = row[j], (i + 1, j, False)
            if before[j + 1] + 1 < best:
                best, step = before[j + 1] + 1, (i, j + 1, False)
            # "nursery maid" and "nurserymaid" are the same words, joined or not.
            if j and word == said[j - 1] + heard and before[j - 1] <= best:
                best, step = before[j - 1], (i, j - 1, True)
            elif i and isinstance(word, str) and isinstance(written[i - 1], str) and written[i - 1] + word == heard and cost[-2][j] <= best:
                best, step = cost[-2][j], (i - 1, j, True)
            if isinstance(word, tuple):
                for start in range(j, max(-1, j - LONGEST_NUMBER), -1):
                    if not number[start]:
                        break
                    if before[start] < best and stands_for(word, tuple(said[start:j + 1])):
                        best, step = before[start], (i, start, True)
            row.append(best)
            how.append(step)
        cost.append(row)
        steps.append(how)
    return cost, steps


def unsaid(text, spoken):
    """(how many written words nobody said, how many words were said)."""
    said = spoken_words(spoken)
    return align(written_words(text), said)[0][-1][-1], len(said)


def matches(written, said):
    """Which written words were said, and which said words were written: two lists of booleans."""
    _, steps = align(written, said)
    i, j, found, used = len(written), len(said), [False] * len(written), [False] * len(said)
    while i or j:
        up, left, matched = steps[i][j]
        if matched:
            found[up:i] = [True] * (i - up)
            used[left:j] = [True] * (j - left)
        i, j = up, left
    return found, used


def inserted(text, spoken):
    """Words written where nothing was said that could have been misheard: pure inventions.

    Between two words that were found, each unknown word may be a mishearing of one said word.
    Those that are left over have nothing to stand for.
    """
    written, said = written_words(text), spoken_words(spoken)
    found, used = matches(written, said)
    out = unknown = free = 0
    i = j = 0
    while i < len(written) or j < len(said):
        if i < len(written) and not found[i]:
            unknown, i = unknown + 1, i + 1
        elif j < len(said) and not used[j]:
            free, j = free + 1, j + 1
        else:
            out, unknown, free = out + max(0, unknown - free), 0, 0
            while i < len(written) and found[i] and j < len(said) and used[j]:
                i, j = i + 1, j + 1
            # Joined words and figures use up different numbers of words on the two sides.
            while i < len(written) and found[i] and not (j < len(said) and used[j]):
                i += 1
            while j < len(said) and used[j] and not (i < len(written) and found[i]):
                j += 1
    return out + max(0, unknown - free)


FILLERS = ("you know", "i mean", "um", "uh", "er", "erm", "uhm", "hmm", "mm", "like")


def takes_back(said, meant):
    """Whether the speaker gave up words with content, such as "on Tuesday, no wait".

    Hesitations, and words said twice in a row, are not that: leaving them out loses nothing.
    """
    words = spoken_words(said)
    _, used = matches(written_words(meant), words)
    i = 0
    while i < len(words):
        if used[i]:
            i += 1
            continue
        start = i
        while i < len(words) and not used[i]:
            i += 1
        dropped = f" {' '.join(words[start:i])} "
        for filler in FILLERS:
            while f" {filler} " in dropped:
                dropped = dropped.replace(f" {filler} ", " ")
        # "dollars", "percent", "dot" and "at" are there as a symbol.
        dropped = [w for w in dropped.split() if w not in BETWEEN and w != "at"]
        before = [w for w in words[:start] if w not in FILLERS][-len(dropped):]
        after = [w for w in words[i:] if w not in FILLERS][:len(dropped)]
        if dropped and dropped != after and dropped != before and len(set(dropped)) > 1:
            return True
        if len(set(dropped)) == 1 and dropped[0] not in (*before, *after):
            return True
    return False


def share(pairs):
    """Written words that nobody said, for every word that was said, over many (text, spoken) pairs.

    Divided by the words said and not by those written. Otherwise a model that leaves out more
    would look worse without having added anything.
    """
    counts = [unsaid(text, spoken) for text, spoken in pairs]
    return sum(c[0] for c in counts) / max(1, sum(c[1] for c in counts))
