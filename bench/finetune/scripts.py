"""Writes dictations for a synthetic voice to read: what is said, and what is meant.

    python3 bench/finetune/scripts.py 5     # print five of them

Every sentence is built from a frame such as "Move {meeting} to {day}." Then it may get the
things people do when they talk: an "um", a repeated word, a sentence begun twice, or a
value taken back ("on Tuesday, no wait, Wednesday"). The meant text only ever leaves words
out and writes numbers in figures. `test_finetune.py` checks that with unsaid.py.

Some frames hold "sorry", "actually", "no" or "I mean" as real words. Without them, a model
would learn to delete those words everywhere.

Everything here was written for Cadence. None of it comes from the Voice Arena clips.
"""
import random
import sys

SMALL = "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen".split()
TENS = ["", "", *"twenty thirty forty fifty sixty seventy eighty ninety".split()]
ORDINAL = {"one": "first", "two": "second", "three": "third", "five": "fifth", "eight": "eighth", "nine": "ninth", "twelve": "twelfth"}


def words(n):
    if n < 20:
        return SMALL[n]
    if n < 100:
        return TENS[n // 10] + (" " + SMALL[n % 10] if n % 10 else "")
    if n < 1000:
        return SMALL[n // 100] + " hundred" + (" " + words(n % 100) if n % 100 else "")
    return words(n // 1000) + " thousand" + (" " + words(n % 1000) if n % 1000 else "")


def ordinal(n):
    *start, last = words(n).split()
    last = ORDINAL.get(last) or (last[:-1] + "ieth" if last.endswith("y") else last + "th")
    return " ".join([*start, last])


def suffix(n):
    return "th" if 10 < n % 100 < 14 else {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")


PEOPLE = """Marta Owen Lucia Tomas Ingrid Felix Hannah Mateo Wei Aisha Dmitri Carla Joel Naomi Bruno Elif Samir Greta Hugo Leila
Oscar Petra Quentin Rosa Stefan Tara Umar Vera Walter Yuki Zoe Callum Diego Esther Farah Gavin Helena Ivan Jasmine Kofi""".split()
MONTHS = "January February March April May June July August September October November December".split()
DAYS = "Monday Tuesday Wednesday Thursday Friday Saturday Sunday".split()


def same(options):
    return lambda r: (lambda x: (x, x))(r.choice(options))


def count(r):
    n = r.choice([r.randint(10, 99), r.randint(100, 999), 10 * r.randint(11, 99), 100 * r.randint(11, 99)])
    return words(n), f"{n:,}"


def time(r):
    hour, minute, half = r.randint(1, 12), r.choice([0, 0, 15, 30, 45, 10, 20, 5]), r.choice(["a.m.", "p.m."])
    said = words(hour) + ("" if not minute else " oh five" if minute == 5 else " " + words(minute))
    return f"{said} {half[0]} {half[2]}", f"{hour}{f':{minute:02}' if minute else ''} {half}"


def date(r):
    month, day = r.choice(MONTHS), r.randint(1, 28)
    return f"{month} {ordinal(day)}", f"{month} {day}{suffix(day)}"


def year(r):
    y = r.choice([r.randint(1950, 1999), r.randint(2010, 2029), r.randint(1901, 1909)])
    end = y % 100
    return f"{words(y // 100)} {('oh ' if end < 10 else '') + words(end)}", str(y)


def money(r):
    kind = r.random()
    if kind < .35:
        dollars, cents = r.randint(2, 99), r.choice([25, 50, 75, 99, 40])
        return r.choice([f"{words(dollars)} dollars and {words(cents)} cents", f"{words(dollars)} {words(cents)}"]), f"${dollars}.{cents}"
    if kind < .55:
        n = r.choice([2, 3, 5, 12, 40])
        return f"{words(n)} million dollars", f"${n} million"
    n = r.choice([r.randint(11, 99), 10 * r.randint(11, 99), 1000 * r.randint(2, 90), 100 * r.randint(11, 99)])
    return f"{words(n)} dollars", f"${n:,}"


def percent(r):
    n = r.randint(2, 98)
    if r.random() < .4:
        d = r.randint(1, 9)
        return f"{words(n)} point {words(d)} percent", f"{n}.{d}%"
    return f"{words(n)} percent", f"{n}%"


def version(r):
    parts = [r.randint(1, 19) for _ in range(r.choice([2, 2, 3]))]
    return "version " + " point ".join(map(words, parts)), "version " + ".".join(map(str, parts))


def email(r):
    first, last = r.choice(PEOPLE).lower(), r.choice("ortiz lang mercer dale novak finch ruiz holt".split())
    place, end = r.choice("example brightleaf oakridge lumen".split()), r.choice(["com", "io", "org"])
    return f"{first} dot {last} at {place} dot {end}", f"{first}.{last}@{place}.{end}"


SLOTS = {
    "person": same(PEOPLE), "day": same(DAYS), "time": time, "date": date, "year": year, "money": money, "percent": percent,
    "count": count, "version": version, "email": email,
    "meeting": same(["the design review", "the budget call", "our stand-up", "the interview", "the client demo", "the planning session", "lunch", "the site visit"]),
    "thing": same(["the invoice", "the contract", "the slides", "the draft", "the test results", "the floor plan", "the schedule", "the press release", "the recipe", "the signed form"]),
    "place": same(["Lisbon", "Denver", "the north office", "the warehouse", "Oslo", "the lobby", "Toronto", "the second floor", "Leeds"]),
    "team": same(["sales", "support", "finance", "the design team", "legal", "the night shift", "marketing", "facilities"]),
    "tech": same(["the login page", "the search index", "the payment service", "the cache", "the settings screen", "the upload queue", "the date picker", "the audit log"]),
    "adjective": same(["slow", "confusing", "expensive", "reliable", "noisy", "late", "clear", "short"]),
}

# {train, validation}. The two never share a frame.
FRAMES = {
    "train": """Move {meeting} to {day}.
Can you send {thing} to {person} by {day}?
Please remind {person} about {meeting} at {time}.
We sold {count} units by {date}.
The total came to {money}, including delivery.
Revenue went up {percent} compared with last year.
I'll meet {person} in {place} on {date}.
Email {person} at {email} if anything changes.
We need to upgrade to {version} before {day}.
There's a bug in {tech} that only shows up after {time}.
Add a test for {tech}, then ask {person} to review it.
The building opened in {year} and was restored in {year}.
{person} and {person} will handle {thing}.
Order {count} chairs for {place}.
Book a table for {day} at {time}.
I spoke with {team} and they want {thing} first.
Our budget is {money}, so {team} has to wait.
Only {percent} of people finish the form.
Could you check whether {tech} still works in {version}?
{meeting} starts at {time}, not {time}.
Put {thing} in the shared folder and tell {team}.
The flight to {place} leaves on {date} at {time}.
Refactor {tech} so it returns early when the list is empty.
Write a short reply to {person} and say that {thing} is on its way.
Let's keep it {adjective}, because {person} only has a few minutes.
The old one was {adjective} and nobody liked it.
Hi {person}, thanks for sending {thing}.
We had {count} visitors on {day}, which is a record.
Ask {team} how much they spent in {year}.
My notes say {money} per month for {place}.
The patient slept well and ate breakfast at {time}.
Turn off the lights in {place} before you leave.
Buy milk, eggs and bread on the way home.
If {person} agrees, we can sign {thing} on {day}.
The meeting with {team} went better than I expected.
Rename the button in {tech} and update the help text.
Take the second left after the bridge.
I'd like to change my appointment to {date}.
Summarize {thing} in three bullet points.
Tell {team} that {meeting} is cancelled.""".split("\n"),
    "validation": """Push {meeting} back until {day}, please.
{person} will bring {thing} to {place}.
The repair cost {money} in the end.
Sales in {place} fell by {percent} after {date}.
Try {version} and see if {tech} loads faster.
We counted {count} boxes at {time}.
Write to {email} and ask for {thing}.
Since {year}, {team} has moved twice.
Let {person} know that the door code has changed.
The new plan is less {adjective} than the last one.""".split("\n"),
}
# Words that often announce a correction, used as ordinary words. Nothing may be left out here.
KEEP = {
    "train": """I'm sorry about the delay with {thing}.
Actually, I really like the new version of {tech}.
No, we can't move {meeting} to {day}.
I know what you mean, but {team} disagrees.
Wait for {person} before you start.
I mean it when I say {thing} is important.
She said no, and I think she was right.
It looks like {person} is going to be late.
You know {person} better than I do.
It was a very, very long day.
We would rather meet on {day}.
Scratch the surface and you'll see the old paint.
I actually finished {thing} yesterday.
Tell {person} I said sorry.""".split("\n"),
    "validation": """Sorry, I can't make it to {meeting}.
Do you know what {person} likes to eat?
There is no actual reason to wait.
What I mean is that {team} needs more time.""".split("\n"),
}
# Beginnings that BEGINNINGS uses for false starts, here as the start of what is really meant.
KEEP_MORE = """What I want is {thing} by {day}.
What we need is a quiet room in {place}.
The thing is, {team} already has {thing}.
I think we should move {meeting} to {day}.
I think {person} is right about {tech}.
We should ask {person} before {day}.
We should buy {count} chairs, not {count}.
Can we meet in {place} at {time}?
Maybe if {person} helps, we can finish {thing} by {day}.
Let's just take the train to {place}.
I was going to call {person}, but {team} got there first.
Could you tell me where {thing} is?
So the budget is {money}, and that includes {thing}.
{meeting} is on {day}. No changes there.
I like {place}, and I like {place} even more.
{person} said it was fine, and {person} said so too.""".split("\n")
CUES = ["no wait", "sorry", "I mean", "no", "actually no", "or rather", "make that", "no sorry", "wait no", "scratch that", "actually"]
BEGINNINGS = ["I think we", "So the", "Can we", "What I want", "We should", "I was going to", "Maybe if", "Let's just", "The thing is, we", "Could you"]
FILLERS = ["um", "uh", "um", "uh", "you know", "I mean", "like"]


def lower_first(text):
    return text if text.startswith(("I ", "I'", *PEOPLE, *DAYS, *MONTHS)) else text[0].lower() + text[1:]


def upper_first(text):
    return text[0].upper() + text[1:]


def fill(r, frame, correct):
    """The frame's text twice, said and meant. With `correct`, one value is first said wrongly."""
    said = meant = ""
    names = [part.split("}")[0] for part in frame.split("{")[1:]]
    wrong = r.randrange(len(names)) if correct and names else -1
    for i, part in enumerate(frame.split("{")):
        if i:
            name, part = part.split("}", 1)
            spoken, written = SLOTS[name](r)
            if i - 1 == wrong:
                other = spoken
                while other == spoken:
                    other = SLOTS[name](r)[0]
                # People often go back a word: "on Tuesday, no wait, on Wednesday".
                back = said.split()[-1] + " " if said.endswith(("on ", "at ", "to ", "in ", "by ")) and r.random() < .5 else ""
                said += f"{other}, {r.choice(CUES)}, {back}"
            said, meant = said + spoken, meant + written
        said, meant = said + part, meant + part
    return upper_first(said), upper_first(meant).replace("m..", "m.")


NUMBER_WORDS = {*SMALL, *TENS[2:], "oh", "hundred", "thousand", "million", "point", "a", "p", "m", "version", "dot",
                "dollars", "and", "cents", "percent", *map(ordinal, range(1, 32))}


def stumble(r, said):
    """Adds hesitations and repeats to what is said. The meant text does not change."""
    tokens = said.split(" ")
    for _ in range(r.choice([0, 1, 1, 2, 3])):
        # Never inside a number: "nineteen um oh two" can no longer be read as one year.
        places = [i for i in range(1, len(tokens)) if not {tokens[i - 1], tokens[i].strip(".,?")} <= NUMBER_WORDS]
        if not places:
            break
        at = r.choice(places)
        if r.random() < .3 and tokens[at].isalpha() and tokens[at].islower() and tokens[at] not in NUMBER_WORDS:
            again = [tokens[at] + ","] if r.random() < .5 else [tokens[at]]
            tokens[at:at] = again
        else:
            if tokens[at - 1][-1].isalnum() and r.random() < .7:
                tokens[at - 1] += ","
            tokens.insert(at, r.choice(FILLERS) + ",")
    said = " ".join(tokens)
    if r.random() < .15:
        said = r.choice(["Um, ", "Uh, ", "Um, so, uh, "]).replace("so, ", "") + lower_first(said)
    if r.random() < .15:
        said = f"{r.choice(BEGINNINGS)}, {r.choice(['', 'uh, ', 'um, ', 'no, '])}{lower_first(said)}"
    return said


def sentence(r, part, more=False):
    kind = r.random()
    if kind < (.3 if more else .18):
        said, meant = fill(r, r.choice(KEEP[part] + KEEP_MORE * more), False)
        return (stumble(r, said) if r.random() < .3 else said), meant
    said, meant = fill(r, r.choice(FRAMES[part]), kind > .72)
    if r.random() < .06:
        # Clearing by voice is off unless a person switches it on, so the model must write this
        # down as it was said. Taught to drop the sentence, it began to drop others too.
        other, kept = fill(r, r.choice(FRAMES[part]), False)
        clear = r.choice(["Scratch that.", "No, scratch that.", "Actually, scratch that."])
        return f"{other} {clear} {said}", f"{kept} {clear} {meant}"
    return (stumble(r, said) if r.random() < .5 else said), meant


def dictation(r, part, more=False):
    """One recording: a list of (said, meant), a sentence each.

    `more` adds what the first exploratory run lacked: beginnings such as "I think we" that are
    meant, and sentences alike in a row, which the model had begun to melt into one.
    """
    out = [sentence(r, part, more) for _ in range(r.choice([1, 1, 2, 2, 3, 3, 4, 5]))]
    if more and r.random() < .3:
        frame, at = r.choice([f for f in FRAMES[part] if "{" in f]), r.randint(0, len(out))
        alike = [fill(r, frame, r.random() < .2) for _ in range(r.choice([2, 2, 3]))]
        out[at:at] = [(stumble(r, said) if r.random() < .3 else said, meant) for said, meant in alike]
    return out


if __name__ == "__main__":
    r = random.Random(3)
    for _ in range(int(sys.argv[1]) if len(sys.argv) > 1 else 5):
        for said, meant in dictation(r, "train"):
            print(f"said:  {said}\nmeant: {meant}")
        print()
