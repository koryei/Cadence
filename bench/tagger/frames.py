"""Invented sentences for the marker. [Square brackets] hold the words to leave out.

Most of them leave nothing out: they use the words people correct themselves with, or repeat
themselves, and mean every word. None of these may appear in `adversarial.txt`.
"""
import re

SLOTS = {
    "who": "Priya|Tomas|Elena|Omar|the client|my sister|the landlord|Jun|the design team|our accountant".split("|"),
    "thing": "the budget|the slide deck|the lease|the login page|the recipe|the travel plan|the survey|the backup job".split("|"),
    "day": "Monday|Tuesday|Thursday|Saturday|tomorrow|next week|the ninth|March third|the 14th".split("|"),
    "day2": "Wednesday|Friday|Sunday|the week after|the tenth|April second|the 21st".split("|"),
    "num": "three|twelve|forty|15|200|six hundred|two thousand".split("|"),
    "num2": "four|thirteen|fifty|25|300|seven hundred|nine thousand".split("|"),
    "verb": "send|review|print|move|cancel|share|rename|archive".split("|"),
    "verb2": "check|delete|sign|postpone|publish|copy|finish|rewrite".split("|"),
    "cue": ("no wait|wait no|sorry|I mean|actually no|no sorry|or rather|make that|scratch that|no actually|"
            "hang on|oh wait|correction|well actually").split("|"),
    "um": "um|uh|er|you know|like|uh um|sort of".split("|"),
    "neg": "not|never|don't|can't|won't|shouldn't|didn't|hardly|only|barely".split("|"),
    "adv": "very|really|much|far|so|way".split("|"),
}
CORRECTIONS = """
Can you {verb} {thing} by [{day}, {cue},] {day2}?
We need [{num}, {cue},] {num2} copies of {thing}.
Ask [{who} to, {cue}, ask] Marta to {verb} {thing}.
I want to [{verb}, {cue},] {verb2} {thing} today.
[Let's meet at the, {cue},] let's talk on the phone instead.
Please [{verb} {thing}, {cue},] {verb2} {thing} before {day}.
[I think we, I think we] I think we can {verb} {thing}.
[The, the] the plan is [{um},] simple.
[So, {um},] {who} will {verb} {thing} on {day}.
I was [{um}] hoping to {verb} {thing}, [{um},] maybe on {day}.
Don't {verb} {thing} on [{day}, {cue},] {day2}.
We [{um},] can't {verb} {thing} until {day}.
It costs [{num} dollars, {cue},] {num2} dollars, not including tax.
Only {who} can {verb} [the, the] the file.
[When does, {cue},] where does {who} keep {thing}?
[It's, it's] it's not that I {neg} like {thing}, [{um},] it's just late.
"""
MEANT = """
I do not want to {verb} {thing}, and I do not want to {verb2} it either.
{who} said no, so we will not {verb} {thing}.
Actually, {who} was right about {thing}.
It is actually cheaper to {verb} it on {day}.
That is {adv}, {adv} important to {who}.
We waited and waited, but {who} {neg} called.
No, {thing} is not ready.
There is no way to {verb} {thing} except by hand.
We can {verb} everything except {thing}.
Never {verb} {thing} unless {who} agrees.
I {neg} thought {who} would {verb} {thing}.
I mean what I say: {verb} {thing} by {day}.
What do you mean, {who} is sorry?
Sorry, I forgot to {verb} {thing}.
I am sorry that {who} had to wait.
Wait until {day}, then {verb} it.
Tell {who} to wait, no matter what.
It looks like {who} likes {thing}.
I would rather {verb} it than {verb2} it.
Make that change on {day}, and make that the last one.
{num} on {day} and {num2} on {day2}, please.
Invite {who}, and if not {who}, then Marta.
Turn right, then right again at the corner.
Well done, and well worth the wait.
So far, so good, but so much is left.
Not {day}, not {day2}, but soon.
Is it on {day}, or is it on {day2}?
First {verb} {thing}, then {verb2} {thing}, then {verb} it again.
You know {who}, and you know how {who} works.
Hold on to {thing}, and hang on to the receipt.
Yes, yes, a hundred times yes.
Knock knock, who is there?
She had had enough of {thing}.
I know that that is hard for {who}.
The correction to {thing} goes out on {day}.
Add the line "no wait" to {thing}.
It is the kind of work {who} enjoys, sort of a hobby.
We {neg} {verb} on {day}, we {verb} on {day2}.
I can {verb} {thing}, I can {verb2} it, and I can {verb} it again.
Write a function that returns {num}, not {num2}.
Bring {thing}, {thing}, or rather all of it.
We could ask {who}, or rather both of you could.
Invite {who} and {who}, or actually, invite everybody.
It was I mean the worst {day} ever, I mean, truly.
I mean, {who} could {verb} it on {day}.
And, actually, {who} liked {thing}.
It is, I mean, a good idea to {verb} {thing}.
Sorry, {thing} is late, sorry about that.
We should, sorry, I lost my place, {verb} {thing}.
The button that says sorry should say thanks.
Replace the word like with the phrase such as.
He types um whenever he pauses.
Spell the word actually with two l's.
The title is called hold on, and the next one is called make that two.
Do I write well or good here?
Choose between so and very in that line.
She says you know after every sentence.
Delete the line that says no wait and keep the line that says make it {num}.
Higher, higher, higher, there, stop.
Patience, patience, patience.
Please, please, please {verb} {thing}.
Never, never, never {verb} {thing}.
Big, big news from {who}.
A long, long time ago {who} lived here.
Coffee, coffee, and more coffee.
Go, go, go, before {day}.
Ready, steady, go.
{who} can come, {who} can come, and maybe {who}.
I saw {who}. I saw {thing}. I saw it all.
The price went from {num} to {num2} and then back to {num}.
Count {num}, {num2}, {num}, and stop.
Either {day} or {day2}, both are fine.
It is on {day}. It is on {day} because {who} asked.
Hold on tight, and wait for {who}.
Correction fluid is on the shelf next to {thing}.
So that {who} can sleep, turn it down.
Kind of blue is an album, and it is the kind of album {who} likes.
Something like {num} people, or something like that.
You know what I like, and I like what you know.
Is this right, or is the right one the one on the right?
Okay is not the same as good.
Well, the well behind the house is deep.
"""
CORRECTIONS, MEANT = (text.strip().splitlines() for text in (CORRECTIONS, MEANT))


def parse(text):
    """Words, and which of them stand inside [square brackets]."""
    words, drop, inside = [], [], False
    for token in text.split():
        inside = inside or token.startswith("[")
        words.append(re.sub(r"[\[\]]", "", token))
        drop.append(inside)
        inside = inside and "]" not in token
    return words, drop


def sentence(r):
    frame = r.choice(CORRECTIONS if r.random() < 0.45 else MEANT)
    text = re.sub(r"\{(\w+)\}", lambda m: r.choice(SLOTS[m.group(1)]), frame)
    return re.sub(r"^(\W*)(\w)", lambda m: m.group(1) + m.group(2).upper(), text)


def example(r):
    return parse(" ".join(sentence(r) for _ in range(r.choice([1, 1, 2, 3]))))
