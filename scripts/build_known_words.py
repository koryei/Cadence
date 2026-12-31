"""Builds packaging/known-words.txt: English words and real names, in lowercase.

    build_known_words.py WORDS CENSUS_FOLDER FAKER_FOLDER > packaging/known-words.txt

Cadence never changes a word in this list into someone's name. Only needed to update it.

- WORDS: /usr/share/dict/american-english-large, from Debian's wamerican-large (SCOWL).
- CENSUS_FOLDER: dist.all.last, dist.female.first and dist.male.first from
  https://www2.census.gov/topics/genealogy/1990surnames/ (public domain).
- FAKER_FOLDER: the unpacked "faker" package (MIT). It is read as text, never run.

The licences are in packaging/licences.
"""
import ast
import pathlib
import re
import sys
import unicodedata

words, census, faker = map(pathlib.Path, sys.argv[1:])
known = set(words.read_text(encoding="utf8").split())
for name in ("dist.all.last", "dist.female.first", "dist.male.first"):
    known |= {line.split()[0] for line in (census / name).read_text().splitlines()}


def is_latin(word):
    return all(unicodedata.name(letter, "").startswith("LATIN") for letter in word)


for file in faker.glob("faker/providers/person/*/__init__.py"):
    for node in ast.walk(ast.parse(file.read_text(encoding="utf8"))):
        if not isinstance(node, (ast.Assign, ast.AnnAssign)):
            continue
        target = node.targets[0] if isinstance(node, ast.Assign) else node.target
        if not isinstance(target, ast.Name) or "name" not in target.id or "format" in target.id:
            continue
        for value in ast.walk(node):
            if isinstance(value, ast.Constant) and isinstance(value.value, str):
                known |= set(filter(is_latin, re.findall(r"[^\W\d_]+", value.value)))

usable = {unicodedata.normalize("NFC", word.lower()) for word in known if word.isalpha() and len(word) > 2}
# Sorted by bytes, because the app searches it that way.
sys.stdout.buffer.write(b"".join(word + b"\n" for word in sorted(word.encode() for word in usable)))
