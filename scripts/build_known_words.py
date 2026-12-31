"""Builds packaging/known-words.txt: English words and real names, in lowercase.

    build_known_words.py WORDS CENSUS_FOLDER GIVEN_NAMES > packaging/known-words.txt

Cadence never changes a word in this list into someone's name. Only needed to update it.
Every source has to allow being shipped inside the app:

- WORDS: /usr/share/dict/american-english-large, from Debian's wamerican-large. This is
  SCOWL, which allows it if its notices are included. They are in packaging/licences.
- CENSUS_FOLDER: dist.all.last, dist.female.first and dist.male.first from
  https://www2.census.gov/topics/genealogy/1990surnames/. Work of the US government.
- GIVEN_NAMES: from fetch_given_names.py. Wikidata, CC0.
"""
import pathlib
import sys
import unicodedata

words, census, given_names = map(pathlib.Path, sys.argv[1:])
known = set(words.read_text(encoding="utf8").split())
for name in ("dist.all.last", "dist.female.first", "dist.male.first"):
    known |= {line.split()[0] for line in (census / name).read_text().splitlines()}
known |= set(given_names.read_text(encoding="utf8").replace("-", " ").split())


def is_latin(word):
    return all(unicodedata.name(letter, "").startswith("LATIN") for letter in word)


usable = {
    unicodedata.normalize("NFC", word.lower())
    for word in known
    if word.isalpha() and len(word) > 2 and is_latin(word)
}
# Sorted by bytes, because the app searches it that way.
sys.stdout.buffer.write(b"".join(word + b"\n" for word in sorted(word.encode() for word in usable)))
