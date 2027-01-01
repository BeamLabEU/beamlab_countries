defmodule BeamLabCountries.LocaleFormats do
  @moduledoc false
  # Number, date and currency formats by CLDR locale, for `BeamLabCountries.Formats`.
  # `priv/data/formats.json` is generated, see `dev_docs/formats/README.md`.

  @path Path.join([:code.priv_dir(:beamlab_countries), "data", "formats.json"])
  @external_resource @path

  @data @path |> File.read!() |> JSON.decode!()

  # Keyed in lower case: a language code is matched whatever its case.
  @locales Map.new(@data["locales"], fn {code, data} ->
             {String.downcase(code),
              %{
                decimal: data["decimal"],
                group: data["group"],
                currency_decimal: data["currency_decimal"] || data["decimal"],
                currency_group: data["currency_group"] || data["group"],
                date: data["date"],
                currency: data["currency"],
                currency_patterns: data["currency_patterns"] || %{},
                symbols: data["symbols"]
              }}
           end)

  @aliases Map.new(@data["aliases"], fn {code, target} ->
             {String.downcase(code), String.downcase(target)}
           end)

  @type t :: %{
          decimal: String.t(),
          group: String.t(),
          currency_decimal: String.t(),
          currency_group: String.t(),
          date: String.t(),
          currency: String.t(),
          currency_patterns: %{String.t() => String.t()},
          symbols: %{String.t() => String.t()}
        }

  @doc """
  The formats of a language code (`"et"`, `"pt-PT"`, `"pt_PT"`), or of the nearest one CLDR
  has with subtags cut from the end (`"en-EE"` is `"en"`). `nil` for an unknown language.
  """
  @spec get(term()) :: t() | nil
  def get(locale) do
    with key when is_binary(key) <- key(locale), do: Map.fetch!(@locales, key)
  end

  @doc """
  The sign `locale` writes `currency_code` with, or the code itself when it has none.
  """
  @spec symbol(term(), String.t()) :: String.t()
  def symbol(locale, currency_code), do: locale |> key() |> find_symbol(currency_code)

  # A locale's file lists only the signs that differ from its parent's.
  defp find_symbol(nil, code), do: code

  defp find_symbol(key, code) do
    case @locales do
      %{^key => %{symbols: %{^code => symbol}}} -> symbol
      _ -> key |> cut() |> key() |> find_symbol(code)
    end
  end

  defp key(locale) when is_binary(locale) do
    locale |> String.trim() |> String.replace("_", "-") |> String.downcase() |> nearest()
  end

  defp key(_locale), do: nil

  defp nearest(nil), do: nil
  defp nearest(key) when is_map_key(@locales, key), do: key
  defp nearest(key) when is_map_key(@aliases, key), do: Map.fetch!(@aliases, key)
  defp nearest(key), do: key |> cut() |> nearest()

  defp cut(key) do
    case String.split(key, "-") do
      [_language] -> nil
      subtags -> subtags |> Enum.drop(-1) |> Enum.join("-")
    end
  end
end
