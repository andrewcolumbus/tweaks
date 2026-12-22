"""Runs 6Switch's layout code on this Mac. Run with: python3 -m unittest discover tests"""

import ctypes
import subprocess
import tempfile
import unittest
from ctypes import c_bool, c_float, c_int
from pathlib import Path

SOURCE = Path(__file__).parent.parent / "6Switch" / "SXLayout.c"
SCREENS = {"iPhone 4S": (320, 480), "iPhone 5": (320, 568), "iPad": (768, 1024)}


class Metrics(ctypes.Structure):
    _fields_ = [("trayHeight", c_float), ("cardWidth", c_float), ("cardHeight", c_float)]


class LayoutTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tmp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(tmp.cleanup)
        library = Path(tmp.name) / "layout.dylib"
        subprocess.run(["cc", "-Wall", "-Werror", "-shared", "-o", library, SOURCE], check=True)
        cls.c = ctypes.CDLL(str(library))
        for name, result, arguments in (
            ("SXMetricsForScreen", Metrics, [c_float, c_float, c_bool]),
            ("SXCardX", c_float, [c_int, Metrics]),
            ("SXContentWidth", c_float, [c_int, Metrics]),
            ("SXSnapOffset", c_float, [c_float] * 6),
            ("SXDragDirection", c_int, [c_float, c_float]),
            ("SXDragAlpha", c_float, [c_float, c_float]),
            ("SXShouldClose", c_bool, [c_float, c_float, c_float]),
        ):
            function = getattr(cls.c, name)
            function.restype, function.argtypes = result, arguments

    def test_tray_leaves_part_of_the_app_visible_on_every_screen(self):
        for name, (width, height) in SCREENS.items():
            for landscape in (False, True):
                with self.subTest(name, landscape=landscape):
                    m = self.c.SXMetricsForScreen(width, height, landscape)
                    self.assertLessEqual(m.trayHeight, 0.56 * (width if landscape else height))
                    self.assertGreaterEqual(m.cardHeight, 80)
                    self.assertGreaterEqual(m.cardWidth, 48)

    def test_size_does_not_depend_on_which_way_round_the_screen_is_given(self):
        a = self.c.SXMetricsForScreen(320, 568, True)
        b = self.c.SXMetricsForScreen(568, 320, True)
        self.assertEqual((a.trayHeight, a.cardWidth), (b.trayHeight, b.cardWidth))

    def test_cards_do_not_overlap_and_fit_the_content(self):
        m = self.c.SXMetricsForScreen(320, 480, False)
        self.assertGreater(self.c.SXCardX(1, m), self.c.SXCardX(0, m) + m.cardWidth)
        self.assertGreater(self.c.SXContentWidth(3, m), self.c.SXCardX(2, m) + m.cardWidth)

    def test_a_swipe_up_or_down_closes(self):
        for name, way in (("up", -1), ("down", 1)):
            with self.subTest(name):
                self.assertTrue(self.c.SXShouldClose(way * 80, 0, 140), "dragged far enough")
                self.assertTrue(self.c.SXShouldClose(way * 20, way * 900, 140), "flicked")
                self.assertFalse(self.c.SXShouldClose(way * 20, 0, 140), "short drag")
                self.assertFalse(self.c.SXShouldClose(way * 5, way * 900, 140), "a twitch")
                self.assertFalse(self.c.SXShouldClose(way * 80, way * -500, 140), "changed their mind")
                self.assertFalse(self.c.SXShouldClose(way * 20, way * -900, 140), "flicked back")

    def test_card_fades_the_same_way_up_and_down(self):
        self.assertEqual(self.c.SXDragAlpha(0, 140), 1)
        self.assertEqual(self.c.SXDragAlpha(-70, 140), self.c.SXDragAlpha(70, 140))
        self.assertAlmostEqual(self.c.SXDragAlpha(-500, 140), 0.3, places=5)

    def snap(self, start, target, velocity=0):
        return self.c.SXSnapOffset(start, target, velocity, 320, 120, 1000)

    def test_swiping_moves_one_whole_page_at_a_time(self):
        self.assertEqual(self.snap(640, 300, -2), 320, "apps to music")
        self.assertEqual(self.snap(320, -200, -3), 0, "music to toggles")
        self.assertEqual(self.snap(0, 900, 3), 320, "a hard swipe still stops at music")
        self.assertEqual(self.snap(320, 340), 320, "a nudge goes back")
        self.assertEqual(self.snap(0, -50, -1), 0, "nothing before the toggles")

    def test_a_short_swipe_is_enough(self):
        self.assertEqual(self.snap(640, 600), 320, "an eighth of the page")
        self.assertEqual(self.snap(320, 325, 0.1), 640, "a light flick")
        self.assertEqual(self.snap(640, 660), 760, "on by one card")
        self.assertEqual(self.snap(880, 875, -0.1), 760, "back by one card")
        self.assertEqual(self.snap(1000, 980), 880, "back from the end, where cards don't line up")
        self.assertEqual(self.snap(760, 765), 760, "a nudge stays")

    def test_cards_line_up_and_a_hard_swipe_back_stops_at_the_first(self):
        self.assertEqual(self.snap(640, 870, 1), 880)
        self.assertEqual(self.snap(880, 5000, 4), 1000, "stops at the last card")
        self.assertEqual(self.snap(880, 100, -4), 640)

    def test_only_a_clearly_vertical_start_grabs_a_card(self):
        undecided, sideways, vertical = range(3)
        for dx, dy, expected, why in (
            (5, 0, sideways, "straight across"),
            (-5, 7, sideways, "a thumb's arc, steeper than it is wide"),
            (0, 12, vertical, "straight down"),
            (-4, -12, vertical, "up, leaning a little"),
            (2, 3, undecided, "too early to tell"),
            (1, 8, undecided, "probably down, but wait"),
        ):
            with self.subTest(why):
                self.assertEqual(self.c.SXDragDirection(dx, dy), expected)


if __name__ == "__main__":
    unittest.main()
