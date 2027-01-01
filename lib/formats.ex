defmodule BeamLabCountries.Formats do
  @moduledoc """
  Formats numbers, dates and money the way a country or a language writes them.

  Every function takes one of these first, and returns `nil` for an unknown one:

    * a `%BeamLabCountries.Country{}` or an alpha2 code: the country's `decimal_separator`,
      `thousands_separator`, `date_format` and `currency_format`
    * `{:locale, code}`, a language code with or without a region (`{:locale, "et"}`,
      `{:locale, "pt-PT"}`, also `"pt_PT"`): the formats of that language. A region without
      formats of its own gets the language's (`"en-EE"` is `"en"`)

  The tuple is needed because the codes overlap: `"et"` alone is Ethiopia, not Estonian.

  Separators are CLDR's, so some are non-breaking spaces (`"\\u00A0"` or `"\\u202F"`).
  Negative numbers get an ASCII `-` in front of the whole value.

  Numbers and amounts may be integers, floats or `Decimal` structs. Decimals are formatted
  exactly, never through a float, so they are the right input for prices and invoice totals.

  One format per country is used, taken from its main language; pass `{:locale, code}` for
  another one. Digits are grouped
  by thousands everywhere (no Indian lakh grouping), see `BeamLabCountries.Country`.
  """

  alias BeamLabCountries.Country
  alias BeamLabCountries.Currencies
  alias BeamLabCountries.LocaleFormats

  @date_tokens ~r/YYYY|MM|M|DD|D/

  # Put between an amount and a sign that is a letter ("CHF 5.00").
  @nbsp "\u00A0"

  @type country :: Country.t() | String.t()

  @typedoc "Whose formats to use: a country, or a language code as `{:locale, code}`."
  @type source :: country() | {:locale, String.t()}

  # A `Decimal` struct, matched by shape so that the `decimal` package is not a dependency.
  @type decimal :: %{
          __struct__: Decimal,
          sign: 1 | -1,
          coef: non_neg_integer() | :NaN | :inf,
          exp: integer()
        }

  defguardp is_decimal(value) when is_struct(value, Decimal)

  @doc """
  Formats a number with the separators of a country or language.

  ## Options

    * `:decimals` - digits after the decimal separator, from `0` to `30` (`15` for a float).
      Default: `0` for integers, `2` for floats, and for a `Decimal` the number of
      decimal places it already has. Floats and decimals are rounded (half away from zero),
      integers are padded with zeros.

  ## Examples

      iex> BeamLabCountries.Formats.format_number("DE", 1234567.891)
      "1.234.567,89"

      iex> BeamLabCountries.Formats.format_number("GB", 1234567)
      "1,234,567"

      iex> BeamLabCountries.Formats.format_number("CH", -1234.5, decimals: 1)
      "-1'234.5"

      iex> BeamLabCountries.Formats.format_number("EE", 1234.5)
      "1\\u00A0234,50"

      iex> BeamLabCountries.Formats.format_number("DE", Decimal.new("30921.85"))
      "30.921,85"

      iex> BeamLabCountries.Formats.format_number("DE", Decimal.new("2.675"), decimals: 2)
      "2,68"

      iex> BeamLabCountries.Formats.format_number({:locale, "pt-BR"}, 1234.5)
      "1.234,50"

      iex> BeamLabCountries.Formats.format_number("XX", 1)
      nil

  Raises `ArgumentError` for a `:decimals` outside that range, and for a `Decimal` that is
  `NaN` or infinite. Integers and decimals keep their full precision; floats use binary
  floating-point rounding (`2.675` is stored as `2.67499...`), so use a `Decimal` where
  the last digit matters.
  """
  @spec format_number(source(), number() | decimal(), keyword()) :: String.t() | nil
  def format_number(source, number, opts \\ [])
      when is_number(number) or is_decimal(number) do
    case formats(source) do
      nil ->
        nil

      formats ->
        decimals = decimals!(opts, :decimals, default_decimals(number), number)
        {sign, digits} = digits(number, decimals)
        sign <> group(digits, formats.group, formats.decimal)
    end
  end

  @doc """
  Formats a date with the short date pattern of a country or language.

  Accepts a `Date`, `NaiveDateTime`, `DateTime`, or any map with `:year`, `:month` and `:day`.

  ## Examples

      iex> BeamLabCountries.Formats.format_date("DE", ~D[2026-03-07])
      "07.03.2026"

      iex> BeamLabCountries.Formats.format_date("US", ~D[2026-03-07])
      "3/7/2026"

      iex> BeamLabCountries.Formats.format_date("JP", ~N[2026-03-07 10:00:00])
      "2026/03/07"

      iex> BeamLabCountries.Formats.format_date({:locale, "en-GB"}, ~D[2026-03-07])
      "07/03/2026"

      iex> BeamLabCountries.Formats.format_date("XX", ~D[2026-03-07])
      nil
  """
  @spec format_date(source(), Date.t() | %{year: integer(), month: 1..12, day: 1..31}) ::
          String.t() | nil
  def format_date(source, %{year: year, month: month, day: day}) do
    case formats(source) do
      nil ->
        nil

      %{date: pattern} ->
        Regex.replace(@date_tokens, pattern, fn
          "YYYY" -> format_year(year)
          "MM" -> pad2(month)
          "M" -> Integer.to_string(month)
          "DD" -> pad2(day)
          "D" -> Integer.to_string(day)
        end)
    end
  end

  @doc """
  Formats an amount of money with the separators, currency pattern and currency signs of a
  country or language.

  For a country the currency defaults to its `currency_code`. A language has no currency of
  its own, so `:currency` is needed with `{:locale, code}`. Returns `nil` for an unknown
  country or language, and when there is no currency or it is unknown.

  The sign is the one the language itself uses, from CLDR: `"₽"` in Russian and `"RUB"` in
  English, `"$"` in the United States and `"US$"` in Canada. A currency the language has no
  clear sign for is written as its code. A sign that is a letter never touches the amount
  (`"CHF 5.00"`, with a non-breaking space).

  ## Options

    * `:currency` - an ISO 4217 code to use instead of the country's own
    * `:native` - use the sign of the currency's own country (`"kr"` rather than `"SEK"`),
      whatever the language. Several currencies share one, such as `"$"`. Default: `false`
    * `:decimals` - the fewest digits after the decimal separator, from `0` to `30` (`15` for a
      float).
      Default: the currency's `decimal_digits`
    * `:max_decimals` - round to this many digits instead and drop trailing zeros down to
      `:decimals`, in the same range. Default: `:decimals`, also when it is less than that

  ## Examples

      iex> BeamLabCountries.Formats.format_currency("DE", 1234.56)
      "1.234,56\\u00A0€"

      iex> BeamLabCountries.Formats.format_currency("GB", 1234.56)
      "£1,234.56"

      iex> BeamLabCountries.Formats.format_currency("CH", 1234.56, currency: "CHF")
      "CHF\\u00A01'234.56"

      iex> BeamLabCountries.Formats.format_currency("US", -0.5, currency: "EUR")
      "-€0.50"

      iex> BeamLabCountries.Formats.format_currency("JP", 1234)
      "¥1,234"

      iex> BeamLabCountries.Formats.format_currency("DE", Decimal.new("30921.855"))
      "30.921,86\\u00A0€"

      iex> BeamLabCountries.Formats.format_currency({:locale, "ru"}, 5, currency: "RUB")
      "5,00\\u00A0₽"

      iex> BeamLabCountries.Formats.format_currency({:locale, "en"}, 5, currency: "RUB")
      "RUB\\u00A05.00"

  A price per unit can be far below a cent, and a round forint price needs no decimals:

      iex> BeamLabCountries.Formats.format_currency("US", Decimal.new("0.00003"), max_decimals: 5)
      "$0.00003"

      iex> BeamLabCountries.Formats.format_currency("US", Decimal.new("1.5"), max_decimals: 5)
      "$1.50"

      iex> BeamLabCountries.Formats.format_currency("HU", 1234, decimals: 0, max_decimals: 2)
      "1\\u00A0234\\u00A0Ft"

  A `Decimal` amount is rounded (half away from zero) without going through a float.
  """
  @spec format_currency(source(), number() | decimal(), keyword()) :: String.t() | nil
  def format_currency(source, amount, opts \\ [])
      when is_number(amount) or is_decimal(amount) do
    with %{} = formats <- formats(source),
         code when is_binary(code) <- Keyword.get(opts, :currency, formats.currency_code),
         %{} = currency <- Currencies.get(code) do
      min = decimals!(opts, :decimals, currency.decimal_digits, amount)
      max = max(decimals!(opts, :max_decimals, min, amount), min)

      {sign, digits} = digits(amount, max)

      digits =
        digits |> trim_zeros(max - min) |> group(formats.currency_group, formats.currency_decimal)

      symbol =
        if Keyword.get(opts, :native, false),
          do: currency.symbol_native,
          else: LocaleFormats.symbol(formats.locale, currency.code)

      pattern = Map.get(formats.currency_patterns, currency.code, formats.currency)
      sign <> place_symbol(pattern, digits, symbol)
    else
      _ -> nil
    end
  end

  # Drops up to `count` trailing zeros, and the point when no decimals are left.
  defp trim_zeros(digits, 0), do: digits

  defp trim_zeros(digits, count) do
    {kept, tail} = String.split_at(digits, -count)
    String.trim_trailing(kept <> String.trim_trailing(tail, "0"), ".")
  end

  # CLDR's currency spacing: a no-break space between the amount and a sign whose nearest
  # character is not a symbol, where the pattern has nothing between the two.
  defp place_symbol(pattern, digits, symbol) do
    pattern =
      cond do
        pattern =~ "{{symbol}}{{amount}}" and not (symbol =~ ~r/\p{S}$/u) ->
          String.replace(pattern, "{{symbol}}", "{{symbol}}" <> @nbsp)

        pattern =~ "{{amount}}{{symbol}}" and not (symbol =~ ~r/^\p{S}/u) ->
          String.replace(pattern, "{{symbol}}", @nbsp <> "{{symbol}}")

        true ->
          pattern
      end

    pattern
    |> String.replace("{{amount}}", digits)
    |> String.replace("{{symbol}}", symbol)
  end

  # Absolute value as a "1234.50" string plus its sign. A negative amount that rounds to zero
  # has no sign. Also used by `Currencies.format/3`.
  @doc false
  @spec digits(number() | decimal(), non_neg_integer()) :: {String.t(), String.t()}
  def digits(%{__struct__: Decimal, sign: sign, coef: coef, exp: exp}, decimals)
      when is_integer(coef) do
    scaled = round_scaled(coef, exp + decimals)

    digits =
      scaled |> Integer.to_string() |> String.pad_leading(decimals + 1, "0")

    {whole, fraction} = String.split_at(digits, String.length(digits) - decimals)
    digits = if decimals == 0, do: whole, else: whole <> "." <> fraction
    {if(sign == -1 and scaled != 0, do: "-", else: ""), digits}
  end

  def digits(%{__struct__: Decimal} = decimal, _decimals) do
    raise ArgumentError, "cannot format #{inspect(decimal)}: NaN and infinity have no digits"
  end

  def digits(amount, decimals) when is_integer(amount) do
    sign = if amount < 0, do: "-", else: ""
    {sign, integer_digits(abs(amount), decimals)}
  end

  def digits(amount, decimals) do
    rounded = Float.round(abs(amount), decimals)
    sign = if amount < 0 and rounded != 0, do: "-", else: ""

    # Fixed float output has a size limit in the VM. Large floats are whole numbers,
    # so convert them to integers to preserve their digits without that limit.
    digits =
      if rounded == trunc(rounded),
        do: integer_digits(trunc(rounded), decimals),
        else: :erlang.float_to_binary(rounded, decimals: decimals)

    {sign, digits}
  end

  # coef * 10^shift as an integer, rounding half away from zero when the shift is negative.
  defp round_scaled(coef, shift) when shift >= 0, do: coef * Integer.pow(10, shift)

  defp round_scaled(coef, shift) do
    divisor = Integer.pow(10, -shift)
    quotient = div(coef, divisor)
    if rem(coef, divisor) * 2 >= divisor, do: quotient + 1, else: quotient
  end

  defp default_decimals(%{__struct__: Decimal, coef: coef, exp: exp}) when is_integer(coef),
    do: max(-exp, 0)

  defp default_decimals(number) when is_integer(number) or is_struct(number, Decimal), do: 0
  defp default_decimals(number) when is_float(number), do: 2

  defp integer_digits(integer, decimals) do
    fraction = if decimals == 0, do: "", else: "." <> String.duplicate("0", decimals)
    Integer.to_string(integer) <> fraction
  end

  # Groups the integer part by thousands with `separator` and joins the fraction with `decimal`.
  @doc false
  @spec group(String.t(), String.t(), String.t()) :: String.t()
  def group(digits, separator, decimal) do
    case String.split(digits, ".", parts: 2) do
      [integer, fraction] -> group_integer(integer, separator) <> decimal <> fraction
      [integer] -> group_integer(integer, separator)
    end
  end

  defp group_integer(integer, separator) do
    integer
    |> String.graphemes()
    |> Enum.reverse()
    |> Enum.chunk_every(3)
    |> Enum.map(&(&1 |> Enum.reverse() |> Enum.join()))
    |> Enum.reverse()
    |> Enum.join(separator)
  end

  defp pad2(n), do: n |> Integer.to_string() |> String.pad_leading(2, "0")

  defp format_year(year) do
    sign = if year < 0, do: "-", else: ""
    sign <> (year |> abs() |> Integer.to_string() |> String.pad_leading(4, "0"))
  end

  # `Float.round/2` stops at 15. Integers and decimals are exact; 30 only keeps the text sane.
  defp decimals!(opts, key, default, number) do
    limit = if is_float(number), do: 15, else: 30

    case Keyword.get(opts, key, default) do
      n when is_integer(n) and n in 0..limit//1 ->
        n

      other ->
        raise ArgumentError,
              "#{inspect(key)} must be an integer in 0..#{limit}, got: #{inspect(other)}"
    end
  end

  # What a source writes with, in one shape for a country and a language.
  defp formats({:locale, locale}) do
    with %{} = formats <- LocaleFormats.get(locale) do
      Map.merge(formats, %{locale: locale, currency_code: nil})
    end
  end

  defp formats(%Country{} = country) do
    Map.merge(
      %{
        decimal: country.decimal_separator,
        group: country.thousands_separator,
        date: country.date_format,
        currency: country.currency_format,
        locale: country.number_format_locale,
        currency_code: country.currency_code
      },
      money(country)
    )
  end

  defp formats(code) do
    with %Country{} = country <- BeamLabCountries.get(code), do: formats(country)
  end

  # Money is written with the country's own fields, except where its language has separators
  # for money alone: Austria groups amounts with a point and numbers with a space.
  defp money(country) do
    plain = %{
      currency_decimal: country.decimal_separator,
      currency_group: country.thousands_separator,
      currency_patterns: %{}
    }

    case LocaleFormats.get(country.number_format_locale) do
      %{currency_decimal: decimal, currency_group: group} = formats
      when decimal != formats.decimal or group != formats.group ->
        Map.take(formats, Map.keys(plain))

      %{currency_patterns: patterns} ->
        %{plain | currency_patterns: patterns}

      nil ->
        plain
    end
  end
end
