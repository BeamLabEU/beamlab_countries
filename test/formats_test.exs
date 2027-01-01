defmodule BeamLabCountries.FormatsTest do
  use ExUnit.Case, async: true

  alias BeamLabCountries.Formats

  doctest BeamLabCountries.Formats

  describe "format_number/3" do
    test "accepts a country struct or a case-insensitive code" do
      assert Formats.format_number(BeamLabCountries.get("DE"), 1234.5) == "1.234,50"
      assert Formats.format_number("de", 1234.5) == "1.234,50"
    end

    test "groups by thousands" do
      assert Formats.format_number("GB", 0) == "0"
      assert Formats.format_number("GB", 999) == "999"
      assert Formats.format_number("GB", 1000) == "1,000"
      assert Formats.format_number("GB", 100_000) == "100,000"
      assert Formats.format_number("GB", 1_234_567_890) == "1,234,567,890"
    end

    test ":decimals pads integers and rounds floats" do
      assert Formats.format_number("DE", 5, decimals: 2) == "5,00"
      assert Formats.format_number("DE", 1.005, decimals: 0) == "1"
      assert Formats.format_number("DE", 2.5, decimals: 3) == "2,500"
    end

    test "drops the sign of a negative number that rounds to zero" do
      assert Formats.format_number("GB", -0.001) == "0.00"
      assert Formats.format_number("GB", -1234.5) == "-1,234.50"
    end

    test "returns nil for unknown or non-string countries" do
      assert Formats.format_number("XX", 1) == nil
      assert Formats.format_number(nil, 1) == nil
    end

    test "rejects invalid :decimals" do
      for {amount, limit} <- [{1, 30}, {1.0, 15}], decimals <- [-1, 1.5, limit + 1, nil, "2"] do
        assert_raise ArgumentError, ~r/:decimals.*0\.\.#{limit}/, fn ->
          Formats.format_number("DE", amount, decimals: decimals)
        end
      end
    end

    test "accepts the maximum precision for integers and floats" do
      assert Formats.format_number("DE", 1, decimals: 15) == "1,000000000000000"
      assert Formats.format_number("DE", 1.25, decimals: 15) == "1,250000000000000"
      assert Formats.format_number("DE", 1, decimals: 30) == "1," <> String.duplicate("0", 30)
    end

    test "keeps large integer inputs exact" do
      assert Formats.format_number("US", 123_456_789_012_345_678_901, decimals: 2) ==
               "123,456,789,012,345,678,901.00"
    end

    test "formats very large floats without the VM fixed-output size limit" do
      amount = Float.max_finite()
      expected = Formats.format_number("US", trunc(amount), decimals: 2)

      assert Formats.format_number("US", amount) == expected
      assert Formats.format_number("US", -amount) == "-" <> expected
    end

    test "every country formats a number with its own separators" do
      for c <- BeamLabCountries.all() do
        assert Formats.format_number(c, 1_234_567.5) ==
                 "1#{c.thousands_separator}234#{c.thousands_separator}567#{c.decimal_separator}50",
               c.alpha2
      end
    end
  end

  describe "format_date/2" do
    test "does not pad where the pattern does not" do
      assert Formats.format_date("US", ~D[2026-12-25]) == "12/25/2026"
      assert Formats.format_date("US", ~D[2026-01-02]) == "1/2/2026"
      assert Formats.format_date("TH", ~D[2026-01-02]) == "2/1/2026"
    end

    test "pads short years to four digits" do
      assert Formats.format_date("DE", ~D[0099-01-02]) == "02.01.0099"
      assert Formats.format_date("DE", ~D[0000-01-02]) == "02.01.0000"
      assert Formats.format_date("DE", ~D[-0001-01-02]) == "02.01.-0001"
    end

    test "works with DateTime and plain maps" do
      assert Formats.format_date("GB", ~U[2026-03-07 10:00:00Z]) == "07/03/2026"
      assert Formats.format_date("GB", %{year: 2026, month: 3, day: 7}) == "07/03/2026"
    end

    test "keeps literal text in the pattern" do
      assert Formats.format_date("BG", ~D[2026-03-07]) == "7.03.2026\u202Fг."
    end

    test "returns nil for unknown or non-string countries" do
      assert Formats.format_date("XX", ~D[2026-03-07]) == nil
      assert Formats.format_date(nil, ~D[2026-03-07]) == nil
    end

    test "every country produces a date without leftover tokens" do
      for c <- BeamLabCountries.all() do
        formatted = Formats.format_date(c, ~D[2026-03-07])
        assert formatted =~ "2026", c.alpha2
        refute formatted =~ ~r/[YMD]/u, "#{c.alpha2}: #{formatted}"
      end
    end
  end

  describe "format_currency/3" do
    test "uses the country's currency by default" do
      assert Formats.format_currency("EE", 1234.5) == "1 234,50 €"
      assert Formats.format_currency("US", 1234.5) == "$1,234.50"
    end

    test "uses the currency's decimal digits" do
      assert Formats.format_currency("JP", 1234.4) == "¥1,234"
      assert Formats.format_currency("DE", 3, currency: "JPY") == "3 ¥"
    end

    test ":native selects the native symbol" do
      assert Formats.format_currency("JP", 1, native: true) == "￥1"
      assert Formats.format_currency("SE", 1, native: true) == "1,00\u00A0kr"
    end

    test "returns nil for unknown country or currency" do
      assert Formats.format_currency("XX", 1) == nil
      assert Formats.format_currency("DE", 1, currency: "NOPE") == nil
      assert Formats.format_currency(nil, 1) == nil
      assert Formats.format_currency("DE", 1, currency: nil) == nil
    end

    test "formats very large floats through the shared currency helper" do
      amount = Float.max_finite()
      expected = Formats.format_number("US", trunc(amount), decimals: 2)

      assert Formats.format_currency("US", amount) == "$" <> expected
      assert BeamLabCountries.Currencies.format(-amount, "USD") == "-$" <> expected
    end

    test "places the sign before the pattern and drops it when rounding to zero" do
      assert Formats.format_currency("DE", -1234.56) == "-1.234,56\u00A0€"
      assert Formats.format_currency("US", -0.001) == "$0.00"
      assert Formats.format_currency("US", -0.5) == "-$0.50"
      assert Formats.format_currency("JP", -0.4) == "¥0"
    end

    test "returns nil when the country has no currency" do
      country = %{BeamLabCountries.get("DE") | currency_code: nil}
      assert Formats.format_currency(country, 1) == nil
      assert Formats.format_currency(country, 1, currency: "EUR") == "1,00\u00A0€"
    end
  end

  describe "{:locale, code}" do
    test "is a language, where the same letters alone are a country" do
      assert Formats.format_date({:locale, "et"}, ~D[2026-03-07]) == "07.03.2026"
      assert Formats.format_date("et", ~D[2026-03-07]) == "07/03/2026"
      assert Formats.format_number({:locale, "et"}, 1234.5) == "1\u00A0234,50"
      assert Formats.format_number("et", 1234.5) == "1,234.50"
    end

    test "a region can have formats of its own" do
      amount = Decimal.new("12345.5")

      for {locale, expected} <- [
            {"pt", "€\u00A012.345,50"},
            {"pt-PT", "12\u00A0345,50\u00A0€"},
            {"de", "12.345,50\u00A0€"},
            {"de-CH", "EUR\u00A012'345.50"},
            {"en", "€12,345.50"}
          ] do
        assert Formats.format_currency({:locale, locale}, amount, currency: "EUR") == expected,
               locale
      end
    end

    test "case, underscores and spaces around the code do not matter" do
      for code <- ["pt-PT", "pt_PT", "PT-pt", " pt-PT "] do
        assert Formats.format_number({:locale, code}, 12_345) == "12\u00A0345"
      end
    end

    test "a region without formats takes the language's" do
      assert Formats.format_number({:locale, "en-JP"}, 1234.5) == "1,234.50"
      assert Formats.format_number({:locale, "pt-BR"}, 1234.5) == "1.234,50"
    end

    test "old codes and regions written in another script find theirs" do
      assert Formats.format_date({:locale, "iw"}, ~D[2026-03-07]) ==
               Formats.format_date({:locale, "he"}, ~D[2026-03-07])

      # Taiwan reads Traditional Chinese, where a bare dollar sign is its own.
      assert Formats.format_currency({:locale, "zh-TW"}, 5, currency: "TWD") == "$5.00"
      assert Formats.format_currency({:locale, "zh-CN"}, 5, currency: "TWD") == "NT$5.00"
    end

    test "has no currency of its own" do
      assert Formats.format_currency({:locale, "et"}, 1) == nil
      assert Formats.format_currency({:locale, "et"}, 1, currency: "NOPE") == nil
    end

    test "nil for anything that is not a known language" do
      for code <- ["xx", "xx-EE", "", "-", "-et", nil, :et, 1] do
        assert Formats.format_number({:locale, code}, 1) == nil, inspect(code)
        assert Formats.format_date({:locale, code}, ~D[2026-03-07]) == nil, inspect(code)
        assert Formats.format_currency({:locale, code}, 1, currency: "EUR") == nil, inspect(code)
      end
    end

    test "every country writes as its own locale does" do
      for c <- BeamLabCountries.all() do
        locale = {:locale, c.number_format_locale}
        assert Formats.format_number(c, 12_345.5) == Formats.format_number(locale, 12_345.5)

        assert Formats.format_date(c, ~D[2026-03-07]) ==
                 Formats.format_date(locale, ~D[2026-03-07])

        for code <- ["EUR", "USD", "CHF"] do
          assert Formats.format_currency(c, 12_345.5, currency: code) ==
                   Formats.format_currency(locale, 12_345.5, currency: code),
                 "#{c.alpha2} #{code}"
        end
      end
    end
  end

  describe "currency signs" do
    test "are the ones the language uses" do
      for {source, currency, expected} <- [
            {{:locale, "ru"}, "RUB", "5,00\u00A0₽"},
            {{:locale, "en"}, "RUB", "RUB\u00A05.00"},
            {{:locale, "uk"}, "UAH", "5,00\u00A0₴"},
            {{:locale, "pl"}, "PLN", "5,00\u00A0zł"},
            {{:locale, "en"}, "CNY", "CN¥5.00"},
            {{:locale, "zh"}, "CNY", "¥5.00"},
            {"SE", "SEK", "5,00\u00A0kr"},
            {"US", "SEK", "SEK\u00A05.00"},
            {"US", "USD", "$5.00"},
            {"CA", "CAD", "$5.00"},
            {"CA", "USD", "US$5.00"}
          ] do
        assert Formats.format_currency(source, 5, currency: currency) == expected
      end
    end

    test "a letter never touches the amount, a symbol may" do
      assert Formats.format_currency("US", 5, currency: "CHF") == "CHF\u00A05.00"
      assert Formats.format_currency("US", -5, currency: "CHF") == "-CHF\u00A05.00"
      assert Formats.format_currency("ZA", 5) == "R\u00A05,00"
      assert Formats.format_currency("BR", 5) == "R$\u00A05,00"
      assert Formats.format_currency("KH", 5) == "5.00៛"
      assert Formats.format_currency("US", 5, currency: "SEK", native: true) == "kr\u00A05.00"
    end

    test "no country and language writes an invisible or a doubled sign" do
      codes = BeamLabCountries.Currencies.all_codes()

      for c <- BeamLabCountries.all(), code <- codes do
        text = Formats.format_currency(c, 5, currency: code)
        assert text =~ ~r/[^\s\d.,'’\x{200B}]/u, "#{c.alpha2} #{code}: #{inspect(text)}"
        refute text =~ "{{", "#{c.alpha2} #{code}"
      end
    end

    test "money can have separators and patterns of its own" do
      assert Formats.format_number("AT", 12_345.5) == "12\u00A0345,50"
      assert Formats.format_currency("AT", 12_345.5) == "€\u00A012.345,50"
      assert Formats.format_currency({:locale, "fr-CH"}, 5, currency: "CHF") == "5.00\u00A0CHF"
      # English in Germany puts the euro sign first and other signs last.
      assert Formats.format_currency({:locale, "en-DE"}, 5, currency: "EUR") == "€5,00"
      assert Formats.format_currency({:locale, "en-DE"}, 5, currency: "USD") == "5,00\u00A0US$"
    end

    test "a country struct's own fields are used" do
      country = %{
        BeamLabCountries.get("DE")
        | thousands_separator: "'",
          number_format_locale: nil
      }

      assert Formats.format_currency(country, 1234, currency: "EUR") == "1'234,00\u00A0EUR"
    end
  end

  describe "format_currency/3 decimals" do
    test "default to the currency's own, so no amount is rounded away" do
      assert Formats.format_currency("HU", Decimal.new("12.75")) == "12,75\u00A0Ft"

      assert Formats.format_currency("US", Decimal.new("1.234"), currency: "KWD") ==
               "KWD\u00A01.234"

      assert Formats.format_currency("JP", 1234.4) == "¥1,234"
    end

    test ":decimals sets them" do
      assert Formats.format_currency("US", 5, decimals: 0) == "$5"
      assert Formats.format_currency("US", Decimal.new("1.005"), decimals: 3) == "$1.005"
    end

    test ":max_decimals rounds further and drops zeros down to :decimals" do
      for {amount, opts, expected} <- [
            {"0.000031234", [max_decimals: 5], "$0.00003"},
            {"1.5", [max_decimals: 5], "$1.50"},
            {"1.23456", [max_decimals: 4], "$1.2346"},
            {"1200", [decimals: 0, max_decimals: 4], "$1,200"},
            {"1200.10", [decimals: 0, max_decimals: 4], "$1,200.1"},
            {"-0.000001", [max_decimals: 4], "$0.00"},
            {"100", [decimals: 0, max_decimals: 2], "$100"},
            {"1.5", [max_decimals: 1], "$1.50"}
          ] do
        assert Formats.format_currency("US", Decimal.new(amount), opts) == expected
      end
    end

    test "the language's own mark is dropped with the last zero" do
      assert Formats.format_currency("DE", 5, decimals: 0, max_decimals: 3) == "5\u00A0€"
    end

    test "integers and floats take the same options" do
      assert Formats.format_currency("US", 3, max_decimals: 5) == "$3.00"
      assert Formats.format_currency("US", 0.00003, max_decimals: 5) == "$0.00003"
    end

    test "a tiny exact amount keeps every digit" do
      tiny = Decimal.new("0.00000000000141")
      assert Formats.format_currency("US", tiny, decimals: 18) == "$0.000000000001410000"

      assert Formats.format_currency("US", tiny, decimals: 0, max_decimals: 18) ==
               "$0.00000000000141"
    end

    test "invalid values raise" do
      for key <- [:decimals, :max_decimals],
          {amount, limit, values} <- [
            {1, 30, [-1, 31, 1.5, nil, "2"]},
            {Decimal.new("1"), 30, [-1, 31]},
            {1.5, 15, [-1, 16]}
          ],
          value <- values do
        assert_raise ArgumentError, ~r/#{key}.*0\.\.#{limit}/, fn ->
          Formats.format_currency("US", amount, [{key, value}])
        end
      end
    end
  end

  describe "Decimal amounts" do
    test "format_number/3 is exact" do
      assert Formats.format_number("DE", Decimal.new("30921.85")) == "30.921,85"

      assert Formats.format_number("US", Decimal.new("12345678901234567890.125"), decimals: 3) ==
               "12,345,678,901,234,567,890.125"
    end

    test "default decimals are the ones the Decimal already has" do
      assert Formats.format_number("GB", Decimal.new("5")) == "5"
      assert Formats.format_number("GB", Decimal.new("1.50")) == "1.50"
      assert Formats.format_number("GB", Decimal.new("1E+3")) == "1,000"
      assert Formats.format_number("GB", Decimal.new("0.000125")) == "0.000125"
    end

    test "rounds half away from zero, unlike the nearest float" do
      assert Formats.format_number("GB", Decimal.new("2.675"), decimals: 2) == "2.68"
      assert Formats.format_number("GB", 2.675, decimals: 2) == "2.67"
      assert Formats.format_number("GB", Decimal.new("-2.675"), decimals: 2) == "-2.68"
      assert Formats.format_number("GB", Decimal.new("0.5"), decimals: 0) == "1"
      assert Formats.format_number("GB", Decimal.new("0.4999"), decimals: 0) == "0"
      assert Formats.format_number("GB", Decimal.new("999.995"), decimals: 2) == "1,000.00"
    end

    test "pads with zeros and keeps leading zeros of the fraction" do
      assert Formats.format_number("GB", Decimal.new("3"), decimals: 2) == "3.00"
      assert Formats.format_number("GB", Decimal.new("0.05"), decimals: 2) == "0.05"
      assert Formats.format_number("GB", Decimal.new("0.001"), decimals: 2) == "0.00"
    end

    test "drops the sign of a negative that rounds to zero" do
      assert Formats.format_number("GB", Decimal.new("-0.004"), decimals: 2) == "0.00"
      assert Formats.format_number("GB", Decimal.new("-0"), decimals: 0) == "0"
      assert Formats.format_number("GB", Decimal.new("-0.005"), decimals: 2) == "-0.01"
    end

    test "NaN and infinity raise" do
      for value <- ["NaN", "Infinity", "-Infinity"] do
        assert_raise ArgumentError, ~r/NaN and infinity/, fn ->
          Formats.format_number("GB", Decimal.new(value))
        end
      end
    end

    test "format_currency/3 rounds to the currency's decimal places" do
      assert Formats.format_currency("DE", Decimal.new("30921.855")) == "30.921,86\u00A0€"
      assert Formats.format_currency("DE", Decimal.new("30921.85")) == "30.921,85\u00A0€"
      assert Formats.format_currency("GB", Decimal.new("-1234.5")) == "-£1,234.50"
      assert Formats.format_currency("JP", Decimal.new("1234.5")) == "¥1,235"
      assert Formats.format_currency("DE", Decimal.new("3"), currency: "JPY") == "3\u00A0¥"
      assert Formats.format_currency("US", Decimal.new("-0.001")) == "$0.00"
    end

    test "an invoice total survives where the float does not" do
      # 1.005 is stored as 1.00499999999999989...
      assert Formats.format_currency("US", 1.005) == "$1.00"
      assert Formats.format_currency("US", Decimal.new("1.005")) == "$1.01"
    end

    test "accepts any map shaped like a Decimal, so Decimal 2.x and 3.x both work" do
      assert Formats.format_number("DE", %{__struct__: Decimal, sign: 1, coef: 3_092_185, exp: -2}) ==
               "30.921,85"
    end

    test "unknown country is still nil" do
      assert Formats.format_number("XX", Decimal.new("1")) == nil
      assert Formats.format_currency("XX", Decimal.new("1")) == nil
    end

    test "other terms are still rejected" do
      assert_raise FunctionClauseError, fn -> Formats.format_number("DE", "30921.85") end
      assert_raise FunctionClauseError, fn -> Formats.format_currency("DE", "30921.85") end
    end
  end
end
