"""The three numbers this benchmark reports, and the cause of each failed clip.

They answer different questions and are never added together:

- `zero_edit`: does the text equal the reference, character for character, once the
  whitespace around it is trimmed and a CRLF file is read as an LF one? A capital
  letter, a full stop, or a line break where the reference has a space all count,
  because they are what the person sees. This is the headline figure, and the only one to put beside a
  rival's Zero Edit Rate. `zero_edit_any_whitespace` is the same idea counted the
  way `bench/Sources/BenchCore/Rival/RivalScoring.swift` counts it, which splits
  both sides on whitespace first and so cannot see a paragraph break at all. Both
  are reported, and the difference between them is exactly the clips whose only
  fault is a line break where a space belongs.
- `words_only`: how many words were wrong, missing or extra once capital letters,
  punctuation and whitespace are ignored? The rule is the project's own, the one
  in `bench/accuracy-lab/scoring.py`, so the figure can be read beside our word
  error rate. It shows how much of the gap is misheard words and how much is
  writing.
- `format_only_fixable`: would this clip have matched exactly if only the writing
  had been fixed? **An estimate**, made by a rule stated in
  `formatting_normalised()` below. It is not a measurement of what an ideal
  formatter would produce, because this repository does not have one.

`cause()` names one reason a clip failed, for counting. Its rules are heuristics
and are written where each one is made.

Nothing here reads the reference or the text into the repository: it takes strings
and returns numbers.
"""
import collections
import pathlib
import re

# British spelling -> American spelling, the list the Swift scorer reads. A
# spelling variant is a difference in writing, not a mishearing, so the word
# error rate counts the two as one word, exactly as the accuracy lab does.
VARIANTS = pathlib.Path(__file__).resolve().parent.parent / "Sources/BenchCore/Resources/spelling-variants.txt"

ABBREVIATIONS = {"mr": "mister", "mrs": "missus", "dr": "doctor", "st": "saint"}
SMALL = """zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen
fifteen sixteen seventeen eighteen nineteen""".split()
TENS = ["", "", *"twenty thirty forty fifty sixty seventy eighty ninety".split()]

# The word that ends a number, in its ordinal form: "twenty one" -> "twenty first".
ORDINALS = {
    "one": "first", "two": "second", "three": "third", "four": "fourth", "five": "fifth",
    "six": "sixth", "seven": "seventh", "eight": "eighth", "nine": "ninth", "ten": "tenth",
    "eleven": "eleventh", "twelve": "twelfth", "thirteen": "thirteenth", "fourteen": "fourteenth",
    "fifteen": "fifteenth", "sixteen": "sixteenth", "seventeen": "seventeenth", "eighteen": "eighteenth",
    "nineteen": "nineteenth", "twenty": "twentieth", "thirty": "thirtieth", "forty": "fortieth",
    "fifty": "fiftieth", "sixty": "sixtieth", "seventy": "seventieth", "eighty": "eightieth",
    "ninety": "ninetieth", "hundred": "hundredth", "thousand": "thousandth",
}
# The reverse, so that a date written "6th" and "sixth" and "6" all read the same.
AS_CARDINAL = {ordinal: word for word, ordinal in ORDINALS.items()}

# Phrases people say to take back what they just said. A transcript that kept the
# retracted words will contain one of these, which is how `cause()` spots it.
# "sorry" is here because people take things back with it ("January 23rd, sorry,
# January 29th"); the other conditions in `retraction_kept` stop it matching
# someone who was merely apologising in the text.
RETRACTIONS = ("wait no", "wait, no", "no wait", "no, wait", "actually no", "actually, no",
               "i mean", "scratch that", "make that", "sorry")

CAUSES = ("wrong words", "missing terminal punctuation", "paragraph break differs",
          "number not formatted", "self-correction not applied", "other")


def load_variants():
    if not VARIANTS.exists():
        raise FileNotFoundError(f"{VARIANTS} is missing: the word rule cannot work without it")
    table = {}
    for line in VARIANTS.read_text().splitlines():
        if line and not line.startswith("#"):
            british, american = line.split("\t")
            table[british] = american
    return table


SPELLING = load_variants()


def spelled_out(number):
    """A whole number in words: 62,000 -> sixty two thousand."""
    if number < 20:
        return [SMALL[number]]
    if number < 100:
        return [TENS[number // 10]] + ([SMALL[number % 10]] if number % 10 else [])
    if number < 1000:
        return [SMALL[number // 100], "hundred"] + (spelled_out(number % 100) if number % 100 else [])
    if number < 1_000_000:
        return spelled_out(number // 1000) + ["thousand"] + (spelled_out(number % 1000) if number % 1000 else [])
    if number < 1_000_000_000:
        return spelled_out(number // 1_000_000) + ["million"] + (spelled_out(number % 1_000_000) if number % 1_000_000 else [])
    return [str(number)]


def ordinal(number):
    """A whole number as an ordinal: 31 -> thirty first."""
    words = spelled_out(number)
    return words[:-1] + [ORDINALS.get(words[-1], words[-1])]


def words(text):
    """The project's word rule, as in bench/accuracy-lab/scoring.py.

    Lowercase, hyphens split words, Mr/Mrs/Dr/St written out, whole numbers in
    words, every other mark dropped, and a British spelling turned into the
    American one. "favour" and "favor" are therefore the same word here.
    """
    text = re.sub(r"(?<=\d),(?=\d{3})", "", text.lower())
    text = re.sub(r"[-\u2010-\u2015]", " ", text)
    out = []
    for word in re.sub(r"[^\w\s]|_", "", text).split():
        if word in ABBREVIATIONS:
            out.append(ABBREVIATIONS[word])
        elif word.isascii() and word.isdigit() and int(word) < 1_000_000:
            out += spelled_out(int(word))
        else:
            out.append(SPELLING.get(word, word))
    return out


def distance(truth, heard):
    """Words wrong, missing or extra: the cheapest way to turn one into the other."""
    row = list(range(len(heard) + 1))
    for i, word in enumerate(truth):
        current = [i + 1]
        for j, other in enumerate(heard):
            current.append(min(row[j] + (word != other), row[j + 1] + 1, current[j] + 1))
        row = current
    return row[-1]


def normalise_endings(text):
    """Reads a CRLF or a lone CR as an LF.

    A file saved with Windows line endings is not a different answer, so it must
    never cost a clip. A line break where a space belongs is a different answer,
    and still does.
    """
    return text.replace("\r\n", "\n").replace("\r", "\n")


def zero_edit(reference, text):
    """True when the text is the reference, character for character.

    The whitespace around the whole text and the line endings are forgiven.
    Every other character counts, including a capital letter, a final full stop
    and a paragraph break that the text never made. Text that never arrived is
    never a zero-edit clip.
    """
    heard = normalise_endings(text).strip()
    return bool(heard) and heard == normalise_endings(reference).strip()


def zero_edit_any_whitespace(reference, text):
    """The same question asked the way `RivalScoring.swift` asks it.

    That file splits both sides on whitespace before comparing, so any run of
    space, including a paragraph break, reads as one space. Reported beside the
    headline so that a Mac run of `RivalBench`, which uses that rule, can be read
    against this one: the difference is the clips whose only fault is a break.
    """
    heard = text.split()
    return bool(heard) and heard == reference.split()


def words_only(reference, text):
    """Word error rate with capital letters, punctuation and whitespace ignored.

    Returns the reference's word count and how many words differ, so that a whole
    run can be added up before dividing.
    """
    truth, heard = words(reference), words(text)
    return {"words": len(truth), "edits": distance(truth, heard)}


def _number_words(token):
    """A numeral as words, keeping a decimal point: "4.3" -> four point three."""
    whole, _, fraction = token.partition(".")
    whole = whole.replace(",", "")
    if not whole.isdigit():
        return [token]
    out = spelled_out(int(whole))
    if fraction:
        out = out + ["point"] + [SMALL[int(digit)] for digit in fraction]
    return out


def formatting_normalised(text):
    """What is left once only the *writing* is forgiven. The stated rule of the estimate.

    Forgiven, and nothing else:

    - capital letters
    - every mark of punctuation, including the ones inside a word ("hard-coded" and
      "hard coded" read the same, as they do in the word rule) and the paragraph
      breaks in the reference
    - a number written as a numeral or in words, with or without thousands
      separators and with or without a currency sign: "4,000", "4000",
      "four thousand" and "$4,000" all read as *four thousand*
    - a decimal written as a numeral or in words: "4.3" and "four point three"
    - an ordinal either way: "6th", "sixth" and "6" in a date all read as *six*
    - a number stuck to a letter: "v2" and "v two"

    NOT forgiven, and this is why the figure is an estimate rather than a
    measurement: a date written "January 6" against "1/6", an address written
    "priya.raman@northwind.io" against "priya dot raman at northwind dot io", a
    hyphen that changes a word's meaning, and anything a formatter would have to
    understand the sense of the sentence to choose.
    """
    text = text.lower()
    # "6th" and "31st" first, because the suffix would otherwise look like a letter.
    text = re.sub(r"\b(\d+)(?:st|nd|rd|th)\b", lambda m: " ".join(ordinal(int(m.group(1)))), text)
    # A letter stuck to a number is a difference of writing, not of meaning.
    text = re.sub(r"(?<=[^\W\d_])(?=\d)|(?<=\d)(?=[^\W\d_])", " ", text)
    text = re.sub(r"(?<![\w.])(\d[\d,]*(?:\.\d+)?)", lambda m: " ".join(_number_words(m.group(1))), text)
    text = re.sub(r"[-\u2010-\u2015]", " ", text)
    text = re.sub(r"[^\w\s]|_", " ", text)
    return [AS_CARDINAL.get(word, word) for word in text.split()]


def plain_normalised(text):
    """The same, but without the number rules: only case, punctuation and space.

    Comparing the two normalisations is how `cause()` tells "the number was written
    differently" apart from "something else was written differently".
    """
    text = text.lower()
    text = re.sub(r"[-\u2010-\u2015]", " ", text)
    text = re.sub(r"[^\w\s]|_", " ", text)
    return text.split()


def format_only_fixable(reference, text):
    """True when fixing only the writing would have made this clip an exact match.

    An empty answer is never counted: nothing about the writing is wrong when
    nothing was written.
    """
    if zero_edit(reference, text) or not text.strip():
        return False
    return formatting_normalised(reference) == formatting_normalised(text)


def _described_by_numbers(reference, text):
    """True when the number rules are what makes the two sides agree.

    Both sides must agree once numbers are written alike, and must disagree when
    they are not, or the difference was something else.
    """
    if formatting_normalised(reference) != formatting_normalised(text):
        return False
    return plain_normalised(reference) != plain_normalised(text)


def retraction_kept(reference, text, spoken):
    """True when the text kept words the person said and then took back.

    Three things must hold, so that an ordinary mishearing cannot be blamed on a
    self-correction: the clip must contain one of the phrases people use to take
    something back, the text must be longer than the reference, and every extra
    word must be a word the person really said. The phrase list is only a phrase
    list: a retraction worded in a way it does not know is missed, which is why
    the report says how many clips this finds rather than claiming a total.
    """
    heard, wanted, said = words(text), words(reference), set(words(spoken))
    if len(heard) <= len(wanted):
        return False
    lowered = " ".join(plain_normalised(text))
    if not any(phrase in lowered for phrase in RETRACTIONS):
        return False
    extra = collections.Counter(heard) - collections.Counter(wanted)
    return bool(extra) and set(extra) <= said


def _only_a_retraction(reference, text, spoken):
    """True when the kept retraction is the *only* thing wrong with the words.

    A clip that kept a retraction and also misheard a word is counted as wrong
    words, because a person would have to fix the misheard word by hand as well.
    """
    missing = collections.Counter(words(reference)) - collections.Counter(words(text))
    return retraction_kept(reference, text, spoken) and not missing


def longest_run(text):
    """How many times the same word is said in a row: Whisper's best-known failure."""
    run = best = 0
    previous = None
    for word in words(text):
        run = run + 1 if word == previous else 1
        previous = word
        best = max(best, run)
    return best


def _only_terminal_punctuation_differs(reference, text):
    """True when the two sides are the same but for the marks at the very end."""
    strip = lambda s: re.sub(r"[\s.!?,;:\"'\)\]\u2026]+$", "", s)
    return strip(reference) == strip(text) and strip(reference).strip() != ""


def cause(reference, text, spoken):
    """One reason this clip is not an exact match, or None when it is.

    The rules are tried in this order, and the first that fits is the answer, so
    every failed clip is counted exactly once:

    1. Words differ and the text kept a retraction the person made -> a
       self-correction the engine left in.
    2. Words differ only because a number was written another way -> the number
       was not formatted.
    3. Words differ in any other way -> wrong words. A dropped word lands here.
    4. Words agree, and the number of line breaks differs -> the paragraph break
       differs. The name is not "missing": on this set the text usually has more
       line breaks than the reference, because the engine starts a new line at most
       sentence ends.
    5. Words agree, and only the marks at the very end differ -> missing terminal
       punctuation.
    6. Anything else -> other, which in practice is a capital letter or a mark
       inside the text.

    A clip with both a wrong word and a missing full stop is counted as wrong
    words: one cause per clip, and the word comes first because it is the one a
    person would have to fix by hand.
    """
    if zero_edit(reference, text):
        return None
    reference, text = normalise_endings(reference), normalise_endings(text)
    if words(reference) != words(text):
        if _only_a_retraction(reference, text, spoken):
            return "self-correction not applied"
        if _described_by_numbers(reference, text):
            return "number not formatted"
        return "wrong words"
    if reference.count("\n") != text.count("\n"):
        return "paragraph break differs"
    if _described_by_numbers(reference, text):
        return "number not formatted"
    if _only_terminal_punctuation_differs(reference, text):
        return "missing terminal punctuation"
    return "other"


def score_clip(clip, text):
    """Everything every table needs about one clip. `clip` is a manifest record."""
    reference = clip["reference"]
    counts = words_only(reference, text)
    return {
        "id": clip["id"],
        "domain": clip["domain"],
        "seconds": clip["duration_seconds"],
        "reference": reference,
        "text": text,
        "exact": zero_edit(reference, text),
        "any_whitespace": zero_edit_any_whitespace(reference, text),
        "words": counts["words"],
        "edits": counts["edits"],
        "words_equal": counts["edits"] == 0,
        "fixable": format_only_fixable(reference, text),
        "cause": cause(reference, text, clip["spoken"]),
        "retraction": retraction_kept(reference, text, clip["spoken"]),
        "longest_run": longest_run(text),
    }
