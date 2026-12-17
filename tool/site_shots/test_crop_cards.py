import os, sys, tempfile, unittest
from PIL import Image

sys.path.insert(0, os.path.dirname(__file__))
from crop_cards import crop_card, round_corners, save_small  # noqa: E402

PAGE = (242, 242, 247)


class CropCardTest(unittest.TestCase):
    def setUp(self):
        self.im = Image.new('RGB', (400, 400), PAGE)
        self.im.paste((255, 255, 255), (100, 100, 300, 220))  # white card 200x120

    def test_snaps_loose_box_to_card_edges(self):
        out = crop_card(self.im, (92, 92, 308, 228), radius=20)
        self.assertEqual(out.size, (200, 120))

    def test_snaps_tight_box_out_to_card_edges(self):
        out = crop_card(self.im, (106, 106, 294, 214), radius=20)
        self.assertEqual(out.size, (200, 120))

    def test_corners_are_transparent_and_centre_solid(self):
        out = crop_card(self.im, (92, 92, 308, 228), radius=20)
        self.assertEqual(out.mode, 'RGBA')
        self.assertEqual(out.getpixel((0, 0))[3], 0)
        self.assertEqual(out.getpixel((199, 119))[3], 0)
        self.assertEqual(out.getpixel((100, 60))[3], 255)

    def test_snaps_against_a_given_page_colour(self):
        im = Image.new('RGB', (400, 400), (30, 90, 40))  # card on a green photo, not page grey
        im.paste((255, 255, 255), (100, 100, 300, 220))
        out = crop_card(im, (92, 92, 308, 228), radius=20, page=(30, 90, 40))
        self.assertEqual(out.size, (200, 120))

    def test_exact_box_when_snap_is_off(self):
        out = crop_card(self.im, (92, 92, 308, 228), radius=20, snap=False)
        self.assertEqual(out.size, (216, 136))
        self.assertEqual(out.getpixel((0, 0))[3], 0)

    def test_save_small_keeps_files_under_the_limit(self):
        # A photo-like picture (gradient plus grain) that is over the limit as plain RGBA.
        g = Image.linear_gradient('L').resize((900, 900))
        grain = Image.effect_noise((900, 900), 12)
        photo = Image.merge('RGB', (g, Image.blend(g, grain, 0.3), grain))
        with tempfile.TemporaryDirectory() as d:
            path = os.path.join(d, 'n.png')
            round_corners(photo, 20).save(path, optimize=True)
            self.assertGreater(os.path.getsize(path), 400_000)
            path = save_small(round_corners(photo, 20), path)
            self.assertLessEqual(os.path.getsize(path), 400_000)
            out = Image.open(path).convert('RGBA')
            self.assertEqual(out.getpixel((0, 0))[3], 0)

    def test_save_small_keeps_white_cards_off_the_grey_page(self):
        # A screen-like picture over the limit: grain everywhere (so it won't
        # compress), a page-grey band and a white card band side by side.
        w, h = 1200, 1600
        grain = Image.effect_noise((w, h), 40).convert('RGB')
        im = Image.new('RGB', (w, h), PAGE)
        im.paste(grain.crop((0, 0, w, h // 3)), (0, 0))
        im.paste((255, 255, 255), (100, 1000, 1100, 1500))  # white card on the page grey
        with tempfile.TemporaryDirectory() as d:
            path = save_small(round_corners(im, 20), os.path.join(d, 'n.png'))
            self.assertLessEqual(os.path.getsize(path), 400_000)
            out = Image.open(path).convert('RGBA')
            card, page = out.getpixel((600, 1250)), out.getpixel((50, 1250))
            self.assertGreaterEqual(min(card[:3]), 252, f'card {card}')
            self.assertLessEqual(abs(page[0] - 242) + abs(page[1] - 242) + abs(page[2] - 247), 4, f'page {page}')
            self.assertEqual(out.getpixel((0, 0))[3], 0)

    def test_round_corners_keeps_size(self):
        out = round_corners(Image.new('RGB', (50, 80), 'white'), 10)
        self.assertEqual(out.size, (50, 80))
        self.assertEqual(out.getpixel((0, 0))[3], 0)


if __name__ == '__main__':
    unittest.main()
