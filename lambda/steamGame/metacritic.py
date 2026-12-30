# -*- coding: utf-8 -*-
"""Read Metacritic pages for info_json.sh.

Usage:
  python metacritic.py query <title>
      Prints the title as the path segment of a Metacritic search.
  python metacritic.py search <title> <release year> < search.html
      Prints the path of the game in the search results whose title is the
      given title, or nothing when no result has that title. When several
      results have it, prints the one released in the given year, or nothing
      when none of them was.
  python metacritic.py path <url>
      Prints the path of a game page ("/game/portal-2/") from its URL, or
      nothing when the URL is not of a game page.
  python metacritic.py metalink < store.html
      Prints the Metacritic URL held by the game_area_metalink element of a
      Steam page, or nothing when the page has no such element. Prints "-"
      when the element is there without a link, which is how the page says
      that the game has no Metacritic entry.
  python metacritic.py score <Metascore|User score> < reviews.html
      Reads a critic or user review page for one platform and prints the
      score at its top, "tbd" when the page has no score yet, or nothing when
      the page is not a review page as read here.
"""

import html
import re
import sys
import unicodedata
import urllib.parse

SEARCH_ITEM = 'data-testid="search-item"'
GAME_URL = re.compile(r'https://www\.metacritic\.com(/game/[^/?#]+/)(?:[?#].*)?')
OVERVIEW = 'data-testid="score-card-overview"'
# The Metacritic link of a Steam page sits in the game_area_metalink element.
# The element and the link are on one line on an older page, and the link is on
# a line of its own inside the element on a newer one, so the element is read as
# a whole here instead of line by line.
METALINK_ELEMENT = re.compile(r'id\s*=\s*["\']?game_area_metalink', re.IGNORECASE)
METALINK_HREF = re.compile(r'href\s*=\s*["\']([^"\']*)["\']')
# The element is small, so a missing closing tag bounds the read this far.
METALINK_LENGTH = 2000
METACRITIC_HOST = 'https://www.metacritic.com'
# On a review page the score of the platform is the one large score element,
# in the overview card at the top. Each review below has a smaller one.
LARGE_SCORE = re.compile(r'class="[^"]*\bc-siteReviewScore_large\b[^"]*"[^>]*\btitle="([^"]*)"')
# The large score sits about 300 characters into the card.
OVERVIEW_LENGTH = 2000


def clean(title):
    # Steam puts signs like these in names, and NFKC turns "\u2122" into "TM".
    title = re.sub('[\u2122\u00ae\u00a9]', '', html.unescape(title))
    return re.sub("['\u2019]", '', unicodedata.normalize('NFKC', title))


def normalize(title):
    return ''.join(c for c in clean(title).casefold() if c.isalnum())


def query(title):
    words = re.sub(r'\W+', ' ', clean(title)).split()
    return urllib.parse.quote(' '.join(words), safe='')


def search(page, title, year):
    wanted = normalize(title)
    if not wanted:
        return ''
    matches = []
    for item in page.split(SEARCH_ITEM)[1:]:
        item = item.split('</a>', 1)[0]
        path = re.search(r'href="(/game/[^"/]+/)"', item)
        name = re.search(r'alt="([^"]*)"', item)
        if not path or not name or normalize(name.group(1)) != wanted:
            continue
        released = re.search(r'\b[A-Z][a-z]{2} \d{1,2}, (\d{4})\b', item)
        matches.append((path.group(1), released.group(1) if released else ''))
    if len(matches) == 1:
        return matches[0][0]
    for path, released in matches:
        if year and released == year:
            return path
    return ''


def path(url):
    found = GAME_URL.fullmatch(url.strip())
    return found.group(1) if found else ''


def metalink(page):
    start = METALINK_ELEMENT.search(page)
    if not start:
        return ''
    end = page.find('</div>', start.end())
    block = page[start.end():end if end >= 0 else start.end() + METALINK_LENGTH]
    for href in METALINK_HREF.finditer(block):
        url = html.unescape(href.group(1)).strip()
        if url.startswith(METACRITIC_HOST + '/'):
            return url
    return '-'


def score(page, kind):
    start = page.find(OVERVIEW)
    if start < 0:
        return ''
    found = LARGE_SCORE.search(page, start, start + OVERVIEW_LENGTH)
    if not found:
        return 'tbd'
    label = found.group(1)
    if not label.startswith(kind + ' '):
        return ''
    rest = label[len(kind) + 1:]
    if rest == 'TBD':
        return 'tbd'
    found = re.fullmatch(r'(\d+(?:\.\d+)?) out of \d+', rest)
    return found.group(1) if found else ''


def read_input():
    # A byte that is not UTF-8 must not stop the reading of the rest.
    return sys.stdin.buffer.read().decode('utf-8', 'replace')


def main():
    command = sys.argv[1]
    if command == 'query':
        result = query(sys.argv[2])
    elif command == 'search':
        result = search(read_input(), sys.argv[2], sys.argv[3])
    elif command == 'path':
        result = path(sys.argv[2])
    elif command == 'metalink':
        result = metalink(read_input())
    elif command == 'score':
        result = score(read_input(), sys.argv[2])
    else:
        sys.exit('unknown command: ' + command)
    sys.stdout.write(result + '\n')


if __name__ == '__main__':
    main()
