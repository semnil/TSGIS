# -*- coding: utf-8 -*-
"""Read the Steam store's appdetails response for info_json.sh.

Usage: python app_details.py <app id> < appdetails.json

Prints three lines:
  1. the regular price in yen, "Free" for a free game, or nothing when the
     response gives no price in yen (a game not on sale yet, an app the
     store does not know, or a response that is not JSON)
  2. the English name of the app
  3. the year of the release date, or nothing when the store gives none
"""

import json
import re
import sys


def read_details(app_id, text):
    try:
        response = json.loads(text)
    except ValueError:
        return {}
    if not isinstance(response, dict):
        return {}
    app = response.get(app_id)
    if not isinstance(app, dict) or not app.get('success'):
        return {}
    data = app.get('data')
    return data if isinstance(data, dict) else {}


def regular_price(details):
    if details.get('is_free') is True:
        return 'Free'
    overview = details.get('price_overview')
    if not isinstance(overview, dict) or overview.get('currency') != 'JPY':
        return ''
    initial = overview.get('initial')
    if not isinstance(initial, int) or isinstance(initial, bool):
        return ''
    # The store gives yen in hundredths: 140000 is 1,400 yen.
    return str(initial // 100)


def release_year(details):
    release = details.get('release_date')
    if not isinstance(release, dict):
        return ''
    found = re.search(r'\b\d{4}\b', str(release.get('date', '')))
    return found.group(0) if found else ''


def single_line(value):
    return ' '.join(str(value).split())


def read_input():
    # A byte that is not UTF-8 must not stop the reading of the rest.
    return sys.stdin.buffer.read().decode('utf-8', 'replace')


def main():
    details = read_details(sys.argv[1], read_input())
    sys.stdout.write(regular_price(details) + '\n')
    sys.stdout.write(single_line(details.get('name', '')) + '\n')
    sys.stdout.write(release_year(details) + '\n')


if __name__ == '__main__':
    main()
