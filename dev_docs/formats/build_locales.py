"""Writes priv/data/formats.json: number, date and currency formats per language from Unicode CLDR.

Usage: python3 -I build_locales.py <cldr_dir> <currencies.json> <formats.json>

<cldr_dir>        cache for the downloaded CLDR JSON files (outside the repo), shared with build_formats.py
<currencies.json> priv/data/currencies.json; only signs of these currencies are written
<formats.json>    priv/data/formats.json

The country files are build_formats.py's; this file is the same data by CLDR locale, plus each
locale's currency signs. A sign is written only where it differs from the one the lookup would
find without it: the parent locale's (`de` for `de-AT`), and without a parent the currency code.
"""
import importlib.util
import json
import re
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

spec = importlib.util.spec_from_file_location("build_formats", Path(__file__).with_name("build_formats.py"))
formats = importlib.util.module_from_spec(spec)
spec.loader.exec_module(formats)


def numbers(cache, loc):
    return formats.fetch(cache, f"cldr-numbers-full/main/{loc}/numbers.json")["main"][loc]["numbers"]


def currencies(cache, loc):
    return formats.fetch(cache, f"cldr-numbers-full/main/{loc}/currencies.json")["main"][loc]["numbers"]["currencies"]


def signs(cache, loc, codes):
    """{"USD": "$", ...}; the code itself where CLDR has no sign."""
    data = currencies(cache, loc)
    found = {code: formats.BIDI_MARKS.sub("", data.get(code, {}).get("symbol") or code) for code in codes}
    # Cape Verde's sign is a zero-width space: CLDR writes the escudo's own sign as the decimal mark.
    found = {code: sign if sign.strip("\u200b ") else code for code, sign in found.items()}
    # Japanese writes the full-width yen sign; the plain one is the same sign in every font.
    return {code: sign.replace("\uffe5", "\u00a5") for code, sign in found.items()}


def short_date(cache, loc):
    data = formats.fetch(cache, f"cldr-dates-full/main/{loc}/ca-gregorian.json")["main"][loc]
    short = data["dates"]["calendars"]["gregorian"]["dateFormats"]["short"]
    # Hawaiian names a numbering system (Roman months) beside the pattern; only the pattern is used.
    return formats.BIDI_MARKS.sub("", short["_value"] if isinstance(short, dict) else short)


def parent(loc, available):
    """The nearest available locale with subtags cut from the end, as the Elixir lookup walks."""
    while "-" in loc:
        loc = loc.rsplit("-", 1)[0]
        if loc in available:
            return loc
    return None


def entry(cache, loc, codes):
    data = numbers(cache, loc)
    symbols = {k: formats.BIDI_MARKS.sub("", v) for k, v in data["symbols-numberSystem-latn"].items()}
    pattern = formats.BIDI_MARKS.sub("", data["currencyFormats-numberSystem-latn"]["standard"])
    result = {
        "decimal": symbols["decimal"],
        "group": symbols["group"],
        "date": formats.date_pattern(short_date(cache, loc)),
        "currency": formats.currency_pattern(pattern),
    }
    # Austria and French Switzerland write money with separators of their own.
    for key, source in [("currency_decimal", "currencyDecimal"), ("currency_group", "currencyGroup")]:
        if source in symbols:
            result[key] = symbols[source]
    # English in Europe writes `12.00 US$` and `€12.00`.
    own = {code: formats.currency_pattern(formats.BIDI_MARKS.sub("", data["pattern"]))
           for code, data in currencies(cache, loc).items() if code in codes and "pattern" in data}
    own = {code: pattern for code, pattern in own.items() if pattern != result["currency"]}
    if own:
        result["currency_patterns"] = own
    return result, signs(cache, loc, codes)


def aliases(cache, available):
    """Codes whose cut-off parent would be wrong: `zh-TW` is `zh-Hant`, `iw` is `he`."""
    found = {}
    likely = formats.fetch(cache, "cldr-core/supplemental/likelySubtags.json")["supplemental"]["likelySubtags"]
    for code, target in likely.items():
        if re.fullmatch(r"[a-z]{2,3}-[A-Z]{2}", code) and code not in available and not code.startswith("und"):
            target = target if target in available else parent(target, available)
            # The bare language already is the answer for its own script.
            if target and "-" in target:
                found[code] = target
    renamed = formats.fetch(cache, "cldr-core/supplemental/aliases.json")["supplemental"]["metadata"]["alias"]
    for code, rule in renamed["languageAlias"].items():
        target = rule["_replacement"]
        if re.fullmatch(r"[a-z]{2}", code) and code not in available and target in available:
            found[code] = target
    return found


def main(cldr_dir, currencies_file, output_file):
    cache = Path(cldr_dir)
    cache.mkdir(parents=True, exist_ok=True)
    codes = sorted(json.loads(Path(currencies_file).read_text(encoding="utf-8")))
    available = set(formats.fetch(cache, "cldr-core/availableLocales.json")["availableLocales"]["full"])
    ordered = sorted(available)
    with ThreadPoolExecutor(16) as pool:
        entries = dict(zip(ordered, pool.map(lambda loc: entry(cache, loc, codes), ordered)))
    locales = {}
    for loc in ordered:
        result, own = entries[loc]
        up = parent(loc, available)
        inherited = entries[up][1] if up else {code: code for code in codes}
        different = {code: sign for code, sign in own.items() if sign != inherited[code]}
        locales[loc] = {**result, "symbols": different}
    # One locale per line: a CLDR upgrade is a readable diff.
    lines = ",\n".join(f"    {json.dumps(k)}: {json.dumps(v, ensure_ascii=True)}" for k, v in locales.items())
    content = (f'{{\n  "cldr": {json.dumps(formats.CLDR)},\n'
               f'  "aliases": {json.dumps(aliases(cache, available), sort_keys=True)},\n'
               f'  "locales": {{\n{lines}\n  }}\n}}\n')
    json.loads(content)
    Path(output_file).write_text(content, encoding="utf-8")
    print(f"CLDR {formats.CLDR}; {len(locales)} locales")


if __name__ == "__main__":
    main(*sys.argv[1:4])
