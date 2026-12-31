"""Regression checks for the native Mahjong UI and its shipped translations."""
import re
import unittest
from pathlib import Path

from localize import RESOURCE_ROOT, decode_apple_string, format_arguments, locale_map, parse_strings


def labels(locale):
    path = RESOURCE_ROOT / (locale + ".lproj") / "Localizable.strings"
    return {row.key: row.value for row in parse_strings(path, "Localizable") if "mahjong" in row.key}


class MahjongCopyTests(unittest.TestCase):
    def test_all_shipped_locales_match_the_english_contract(self):
        english = labels("en")
        self.assertTrue(english)
        for locale in locale_map():
            with self.subTest(locale=locale):
                values = labels(locale)
                self.assertEqual(english.keys(), values.keys())
                for key, translated in values.items():
                    self.assertTrue(translated.strip(), key)
                    self.assertEqual(format_arguments(english[key]), format_arguments(translated), key)
                self.assertNotEqual(values["mahjong_discard_win"], values["mahjong_stats_deal_in"])
                self.assertNotEqual(values["mahjong_unlimited"], values["mahjong_no_cap"])

    def test_localized_calls_and_chinese_fallbacks(self):
        chinese = labels("zh-Hans")
        literal = re.compile(r'NSLocalizedString\(\s*"(\w*mahjong\w*)"(?:\s*,\s*value:\s*"((?:[^"\\]|\\.)*)")?')
        used = set()
        for path in RESOURCE_ROOT.parent.rglob("*.swift"):
            swift = path.read_text(encoding="utf-8")
            if "mahjong" not in swift:
                continue
            for key, fallback in literal.findall(swift):
                used.add(key)
                self.assertIn(key, chinese, path)
                if fallback:
                    self.assertEqual(chinese[key], decode_apple_string(fallback), (path, key))
            for first, second in re.findall(r'NSLocalizedString\(\s*[^,()"]+\?\s*"(mahjong_\w+)"\s*:\s*"(mahjong_\w+)"', swift):
                used.update((first, second))
        self.assertEqual(set(chinese), used)


if __name__ == "__main__":
    unittest.main()
