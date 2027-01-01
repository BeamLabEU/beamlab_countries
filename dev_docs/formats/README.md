# Number, date and currency formats

`decimal_separator`, `thousands_separator`, `date_format`, `currency_format` and
`number_format_locale` in `priv/data/countries/{CC}.yaml` are generated from
[Unicode CLDR](https://github.com/unicode-org/cldr-json) by `build_formats.py`. Re-run it to move to a newer CLDR
release (change `CLDR` in the script). It rewrites the five keys at the end of every country file.

## Regenerate

```bash
G=$(mktemp -d)   # downloaded CLDR files are untrusted input: keep them outside the repo
mix run -e 'File.write!("'$G'/langs.json", JSON.encode!(Map.new(BeamLabCountries.all(), &{&1.alpha2, &1.languages_official || []})))'
python3 -I dev_docs/formats/build_formats.py $G/cldr priv/data/countries $G/langs.json
```

The script creates the cache directory and prints the countries that fell back to `en-001`.
It resolves and validates all source data before rewriting any country files.
Run the offline regression tests with `python3 -I dev_docs/formats/test_build_formats.py` and
`python3 -I dev_docs/formats/test_build_locales.py`.

## Formats by language

`priv/data/formats.json` holds the same formats for every CLDR locale, plus the currency signs each
one uses. `Formats` reads it for `{:locale, code}`, and for the signs and money separators of a country.

```bash
python3 -I dev_docs/formats/build_locales.py $G/cldr priv/data/currencies.json priv/data/formats.json
```

- A sign is listed only where it differs from the parent locale's (`de` for `de-AT`), and without a
  parent from the currency code. The Elixir lookup walks the same parents.
- `aliases` are codes whose cut-off parent would be wrong (`zh-TW` is `zh-Hant`), and renamed languages (`iw`).
- `currency_decimal` / `currency_group` (Austria, French Switzerland) and `currency_patterns` (the euro in
  European English) are written only where money differs from the rest of the locale.
- The full-width yen sign is written as `¥`. An invisible sign (Cape Verde) is written as the code, and
  CLDR's `$` as the decimal mark of the escudo is not followed.
- The space between an amount and a sign that is a letter is not in the data: `Formats` applies CLDR's
  `currencySpacing`, which is the same rule in every locale.

JavaScript's `Intl.NumberFormat` reads the same data and is a good check, when its CLDR version is the same
(`process.versions.cldr` in Node) and the amount has five digits (see minimum grouping digits below).

## Currency decimals

`decimal_digits` is ISO 4217's minor unit and `cash_decimal_digits` CLDR's cash digits. To refresh them
download the current ISO list from its maintenance agency (the address is in the script) and run

```bash
python3 -I dev_docs/formats/build_currency_digits.py $G/cldr $G/list-one.xml priv/data/currencies.json
```

A currency ISO has withdrawn keeps CLDR's digits for both. `test/data_integrity_test.exs` names the
currencies that do not have two decimals.

## Rules

- CLDR is organised by locale, not country. First try `<lang>-<CC>` for each official language
  in order (`de-CH`, `nl-BE`). If none exists, try each bare `<lang>` in order (`de` for Germany).
  Otherwise use `en-001` (Antarctica, Bouvet Island, Maldives: no official language CLDR covers).
- Countries with several languages get one format; the Belgian French or Swiss Italian conventions differ.
- Separators and the currency pattern use CLDR's `latn` number system, so `0-9` digits, also for Arabic locales.
- `date_format` is the CLDR *short* Gregorian pattern: `d`/`dd` -> `D`/`DD`, `M`/`MM` -> `M`/`MM`,
  `y`/`yy` -> `YYYY`. Padding is CLDR's (`M/D/YYYY` in the US). Era markers and bidi marks are dropped.
  Countries whose official calendar is not Gregorian (Thailand, Iran, Saudi Arabia) still get Gregorian.
- `currency_format` is the positive part of the CLDR standard currency pattern with `¤` -> `{{symbol}}` and the
  number part -> `{{amount}}`. Negative and accounting forms are not stored.
- Not covered: digit grouping other than thousands (India's lakh grouping `12,34,567`), minimum grouping digits
  (Spanish `1234` vs `12.345`), percent and other number patterns.
