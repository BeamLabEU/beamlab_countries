"""Sets decimal_digits (ISO 4217) and cash_decimal_digits (Unicode CLDR) in priv/data/currencies.json.

Usage: python3 -I build_currency_digits.py <cldr_dir> <list-one.xml> <currencies.json>

<list-one.xml> is the current ISO 4217 list, published by its maintenance agency:
https://www.six-group.com/dam/download/financial-information/data-center/iso-currrency/lists/list-one.xml

`decimal_digits` is the minor unit an amount is kept in (the forint has 2), `cash_decimal_digits` the
decimals still used in cash and everyday prices (the forint has 0). A withdrawn currency is no longer
in the ISO list and takes CLDR's digits for both.
"""
import importlib.util
import json
import sys
import xml.etree.ElementTree as ElementTree
from pathlib import Path

spec = importlib.util.spec_from_file_location("build_formats", Path(__file__).with_name("build_formats.py"))
formats = importlib.util.module_from_spec(spec)
spec.loader.exec_module(formats)


def minor_units(xml):
    units = {}
    for row in ElementTree.fromstring(xml).iter("CcyNtry"):
        code, digits = row.findtext("Ccy"), row.findtext("CcyMnrUnts")
        if code and digits and digits.isdigit():
            units[code] = int(digits)
    if not units:
        raise ValueError("no currencies in the ISO 4217 list")
    return units


def digits(code, iso, fractions):
    """(standard, cash)"""
    cldr = fractions.get(code, fractions["DEFAULT"])
    standard = iso.get(code, int(cldr["_digits"]))
    return standard, min(standard, int(cldr.get("_cashDigits", cldr["_digits"])))


def main(cldr_dir, iso_file, currencies_file):
    cache = Path(cldr_dir)
    cache.mkdir(parents=True, exist_ok=True)
    path = Path(currencies_file)
    currencies = json.loads(path.read_text(encoding="utf-8"))
    iso = minor_units(Path(iso_file).read_text(encoding="utf-8"))
    data = formats.fetch(cache, "cldr-core/supplemental/currencyData.json")["supplemental"]["currencyData"]
    for code, currency in currencies.items():
        currency["decimal_digits"], currency["cash_decimal_digits"] = digits(code, iso, data["fractions"])
    path.write_text(json.dumps(currencies, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"not in the ISO list: {' '.join(sorted(set(currencies) - set(iso)))}")


if __name__ == "__main__":
    main(*sys.argv[1:4])
