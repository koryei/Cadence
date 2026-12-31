"""Prints given names from Wikidata, one on each line. Wikidata's data is CC0.

    fetch_given_names.py > given-names.txt

Only needed to update packaging/known-words.txt. See build_known_words.py.
"""
import http.client
import json
import time
import urllib.parse
import urllib.request

PAGE = 4_000
ATTEMPTS = 4
KINDS = {"male": "Q12308941", "female": "Q11879590", "unisex": "Q3409032", "any": "Q202444"}
QUERY = """SELECT ?item ?label WHERE {{
  {{ SELECT ?item WHERE {{ ?item wdt:P31 wd:{kind} }} ORDER BY ?item LIMIT {page} OFFSET {offset} }}
  OPTIONAL {{ ?item rdfs:label ?label. FILTER(LANG(?label) IN ("en", "mul")) }}
}}"""


def ask(query):
    address = "https://query.wikidata.org/sparql?" + urllib.parse.urlencode({"query": query, "format": "json"})
    request = urllib.request.Request(address, headers={"User-Agent": "known-words-builder/1.0"})
    for attempt in range(1, ATTEMPTS + 1):
        try:
            # An answer that was cut off is not valid JSON, so it cannot go unnoticed.
            return json.load(urllib.request.urlopen(request, timeout=70))["results"]["bindings"]
        except (OSError, http.client.HTTPException, ValueError):
            if attempt == ATTEMPTS:
                raise
            time.sleep(10 * attempt)


names = set()
for kind in KINDS.values():
    offset = 0
    while True:
        rows = ask(QUERY.format(kind=kind, page=PAGE, offset=offset))
        names |= {row["label"]["value"] for row in rows if "label" in row}
        time.sleep(1)
        if len({row["item"]["value"] for row in rows}) < PAGE:
            break
        offset += PAGE
print("\n".join(sorted(names)))
