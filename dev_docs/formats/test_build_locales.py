"""Offline regressions: python3 -I dev_docs/formats/test_build_locales.py."""

import contextlib
import importlib.util
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch


def load(name):
    spec = importlib.util.spec_from_file_location(name, Path(__file__).with_name(f"{name}.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


locales = load("build_locales")
digits = load("build_currency_digits")

NUMBERS = {
    "de": ({"decimal": ",", "group": "."}, "#,##0.00\u00a0¤", {"EUR": "€", "USD": "$"}),
    "de-AT": ({"decimal": ",", "group": "\u00a0", "currencyGroup": "."}, "¤\u00a0#,##0.00", {"EUR": "€", "USD": "$"}),
    "de-XX": ({"decimal": ",", "group": "."}, "#,##0.00\u00a0¤", {"EUR": "€"}),
    "he": ({"decimal": ".", "group": ","}, "\u200f#,##0.00\u00a0\u200f¤", {"EUR": "\u200f€"}),
    "ja": ({"decimal": ".", "group": ","}, "¤#,##0.00", {"JPY": "\uffe5"}),
    "zh": ({"decimal": ".", "group": ","}, "¤#,##0.00", {"SEK": "\u200b"}),
    "zh-Hant": ({"decimal": ".", "group": ","}, "¤#,##0.00", {"USD": "US$"}),
}

OWN = {("de-XX", "EUR"): {"pattern": "¤#,##0.00"}, ("de", "USD"): {"pattern": "#,##0.00\u00a0¤"}}


def fetch(_cache, path):
    if path == "cldr-core/availableLocales.json":
        return {"availableLocales": {"full": list(NUMBERS)}}
    if path.endswith("likelySubtags.json"):
        return {"supplemental": {"likelySubtags": {
            "zh-TW": "zh-Hant-TW", "zh-CN": "zh-Hans-CN", "und-TW": "zh-Hant-TW", "qq-QQ": "qq-Latn-QQ"}}}
    if path.endswith("aliases.json"):
        return {"supplemental": {"metadata": {"alias": {"languageAlias": {
            "iw": {"_replacement": "he"}, "zz": {"_replacement": "yy"}, "zh-guoyu": {"_replacement": "zh"}}}}}}
    if path.endswith("currencyData.json"):
        return {"supplemental": {"currencyData": {"fractions": {
            "DEFAULT": {"_digits": "2"}, "HUF": {"_digits": "0"}, "SEK": {"_digits": "2", "_cashDigits": "0"}}}}}
    loc = path.split("/")[2]
    symbols, pattern, signs = NUMBERS[loc]
    if path.endswith("numbers.json"):
        return {"main": {loc: {"numbers": {"symbols-numberSystem-latn": symbols,
                                           "currencyFormats-numberSystem-latn": {"standard": pattern}}}}}
    if path.endswith("currencies.json"):
        return {"main": {loc: {"numbers": {"currencies": {c: {"symbol": s, **OWN.get((loc, c), {})} for c, s in signs.items()}}}}}
    short = {"_value": "d/M/yy", "_numbers": "M=romanlow"} if loc == "he" else "dd.MM.yy"
    return {"main": {loc: {"dates": {"calendars": {"gregorian": {"dateFormats": {"short": short}}}}}}}


class Build(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.currencies = self.root / "currencies.json"
        self.currencies.write_text(json.dumps({c: {"code": c, "decimal_digits": 9}
                                               for c in ["EUR", "HUF", "JPY", "KWD", "OLD", "SEK", "USD"]}))

    def run_quietly(self, module, *args):
        with patch.object(module.formats, "fetch", side_effect=fetch), contextlib.redirect_stdout(io.StringIO()):
            module.main(self.root / "cache", *args)


class LocaleTests(Build):
    def setUp(self):
        super().setUp()
        self.output = self.root / "formats.json"
        self.run_quietly(locales, self.currencies, self.output)
        self.data = json.loads(self.output.read_text())

    def test_fields(self):
        self.assertEqual(self.data["locales"]["de"], {
            "decimal": ",", "group": ".", "date": "DD.MM.YYYY", "currency": "{{amount}}\u00a0{{symbol}}",
            "symbols": {"EUR": "€", "USD": "$"}})

    def test_money_separators_of_their_own(self):
        self.assertEqual(self.data["locales"]["de-AT"]["currency_group"], ".")
        self.assertNotIn("currency_decimal", self.data["locales"]["de-AT"])

    def test_a_currency_with_a_pattern_of_its_own(self):
        self.assertEqual(self.data["locales"]["de-XX"]["currency_patterns"], {"EUR": "{{symbol}}{{amount}}"})
        # The same as the locale's: not repeated.
        self.assertNotIn("currency_patterns", self.data["locales"]["de"])

    def test_signs_are_the_difference_from_the_parent(self):
        self.assertEqual(self.data["locales"]["de-AT"]["symbols"], {})
        # A sign the parent has and the locale has not is written as the code.
        self.assertEqual(self.data["locales"]["de-XX"]["symbols"], {"USD": "USD"})

    def test_signs_lose_bidi_marks_and_full_width(self):
        self.assertEqual(self.data["locales"]["he"]["symbols"], {"EUR": "€"})
        self.assertEqual(self.data["locales"]["ja"]["symbols"], {"JPY": "¥"})

    def test_an_invisible_sign_is_the_code(self):
        self.assertNotIn("SEK", self.data["locales"]["zh"]["symbols"])

    def test_a_date_pattern_with_its_own_numerals(self):
        self.assertEqual(self.data["locales"]["he"]["date"], "D/M/YYYY")

    def test_aliases(self):
        self.assertEqual(self.data["aliases"], {"iw": "he", "zh-TW": "zh-Hant"})


class DigitsTests(Build):
    ISO = """<ISO_4217><CcyTbl>
      <CcyNtry><Ccy>EUR</Ccy><CcyMnrUnts>2</CcyMnrUnts></CcyNtry>
      <CcyNtry><Ccy>HUF</Ccy><CcyMnrUnts>2</CcyMnrUnts></CcyNtry>
      <CcyNtry><Ccy>KWD</Ccy><CcyMnrUnts>3</CcyMnrUnts></CcyNtry>
      <CcyNtry><Ccy>JPY</Ccy><CcyMnrUnts>0</CcyMnrUnts></CcyNtry>
      <CcyNtry><Ccy>XAU</Ccy><CcyMnrUnts>N.A.</CcyMnrUnts></CcyNtry>
      <CcyNtry><CtryNm>ANTARCTICA</CtryNm></CcyNtry>
    </CcyTbl></ISO_4217>"""

    def test_standard_and_cash_digits(self):
        iso = self.root / "list-one.xml"
        iso.write_text(self.ISO)
        self.run_quietly(digits, iso, self.currencies)
        found = {c: (v["decimal_digits"], v["cash_decimal_digits"])
                 for c, v in json.loads(self.currencies.read_text()).items()}
        self.assertEqual(found, {"EUR": (2, 2), "HUF": (2, 0), "JPY": (0, 0), "KWD": (3, 2),
                                 "OLD": (2, 2), "SEK": (2, 0), "USD": (2, 2)})

    def test_an_empty_list_changes_nothing(self):
        before = self.currencies.read_bytes()
        iso = self.root / "list-one.xml"
        iso.write_text("<ISO_4217/>")
        with self.assertRaises(ValueError):
            self.run_quietly(digits, iso, self.currencies)
        self.assertEqual(self.currencies.read_bytes(), before)


if __name__ == "__main__":
    unittest.main()
