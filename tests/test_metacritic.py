# -*- coding: utf-8 -*-
"""Tests of metacritic.py, the reader of the Steam and Metacritic pages.

Run them from the repository root:

  python -m unittest discover tests

They live outside lambda/ because aws cloudformation package ships everything
under lambda/steamGame in the deployment package.
"""

import os
import subprocess
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
STEAM_GAME = os.path.join(os.path.dirname(HERE), 'lambda', 'steamGame')
METACRITIC_PY = os.path.join(STEAM_GAME, 'metacritic.py')

sys.path.insert(0, STEAM_GAME)

import metacritic  # noqa: E402


class MetalinkTest(unittest.TestCase):
    def test_element_and_link_on_one_line(self):
        # An older page keeps the element and the link on one line.
        page = ('<div class="glance_ctn">'
                '<div id="game_area_metalink"><a href="https://www.metacritic.com/game/pc/portal-2?ftag=MCD-06-10aaa1f" '
                'target="_blank"><img src="https://store.static.com/logo.png"></a></div>'
                '</div>')
        self.assertEqual('https://www.metacritic.com/game/pc/portal-2?ftag=MCD-06-10aaa1f',
                         metacritic.metalink(page))

    def test_link_on_a_line_inside_the_element(self):
        # A newer page puts the link on a line of its own inside the element.
        page = ('<div class="glance_ctn">\n'
                '\t\t\t\t\t\t<div id="game_area_metalink">\n'
                '\t\t\t\t\t\t\t\n'
                '\t\t\t\t\t\t\t<a href="https://www.metacritic.com/game/pc/hades?ftag=MCD-06-10aaa1f" '
                'target="_blank"><img src="https://store.static.com/logo.png"></a>\n'
                '\t\t\t\t\t\t\t\n'
                '\t\t\t\t\t\t</div>\n'
                '\t\t\t\t\t</div>\n')
        self.assertEqual('https://www.metacritic.com/game/pc/hades?ftag=MCD-06-10aaa1f',
                         metacritic.metalink(page))

    def test_element_without_a_link(self):
        # The page says the game has no Metacritic entry. There is nothing to
        # read, and the search must not be used in its place.
        page = ('<div class="glance_ctn">\n'
                '<div id="game_area_metalink">\u307e\u3060\u30ec\u30d3\u30e5\u30fc\u60c5\u5831\u306f\u3042\u308a\u307e\u305b\u3093</div>\n'
                '</div>\n')
        self.assertEqual('-', metacritic.metalink(page))

    def test_element_with_a_link_to_another_site(self):
        page = '<div id="game_area_metalink"><a href="https://www.gamerankings.com/game/1" target="_blank">x</a></div>'
        self.assertEqual('-', metacritic.metalink(page))

    def test_page_without_the_element(self):
        page = '<div class="glance_ctn"><p>No Metacritic link here.</p></div>'
        self.assertEqual('', metacritic.metalink(page))

    def test_attribute_with_single_quotes(self):
        page = "<div id='game_area_metalink'><a href='https://www.metacritic.com/game/pc/doom' target='_blank'>x</a></div>"
        self.assertEqual('https://www.metacritic.com/game/pc/doom', metacritic.metalink(page))

    def test_ampersand_is_unescaped(self):
        page = ('<div id="game_area_metalink"><a href="https://www.metacritic.com/game/pc/x?a=1&amp;b=2" '
                'target="_blank">x</a></div>')
        self.assertEqual('https://www.metacritic.com/game/pc/x?a=1&b=2', metacritic.metalink(page))

    def test_link_after_the_element_is_not_read(self):
        # The scores of the page also link to Metacritic; only the element counts.
        page = ('<div id="game_area_metalink">\u307e\u3060\u30ec\u30d3\u30e5\u30fc\u60c5\u5831\u306f\u3042\u308a\u307e\u305b\u3093</div>\n'
                '<div class="other"><a href="https://www.metacritic.com/game/pc/other" target="_blank">x</a></div>')
        self.assertEqual('-', metacritic.metalink(page))

    def test_command_line_reads_standard_input(self):
        page = ('<div id="game_area_metalink">\n'
                '<a href="https://www.metacritic.com/game/pc/celeste" target="_blank">x</a>\n'
                '</div>\n')
        out = subprocess.run([sys.executable, METACRITIC_PY, 'metalink'],
                             input=page.encode('utf-8'), stdout=subprocess.PIPE, check=True)
        self.assertEqual('https://www.metacritic.com/game/pc/celeste', out.stdout.decode('utf-8').strip())


class UnchangedCommandsTest(unittest.TestCase):
    def test_path_of_a_game_page(self):
        self.assertEqual('/game/portal-2/', metacritic.path('https://www.metacritic.com/game/portal-2/'))
        self.assertEqual('', metacritic.path('https://www.metacritic.com/browse/games/'))

    def test_score_without_a_score_yet(self):
        page = '<div data-testid="score-card-overview"><span>tbd</span></div>'
        self.assertEqual('tbd', metacritic.score(page, 'Metascore'))

    def test_query_of_a_title(self):
        self.assertEqual('Portal%202', metacritic.query('Portal\u2122 2'))


if __name__ == '__main__':
    unittest.main()
