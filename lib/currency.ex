defmodule BeamLabCountries.Currency do
  @moduledoc """
  Currency struct representing ISO 4217 currency data.

  `decimal_digits` is the currency's minor unit in ISO 4217, the decimals an exact amount can
  have. `cash_decimal_digits` is how many of them cash and everyday prices still use (Unicode
  CLDR): `2` and `0` for the Hungarian forint, `2` and `2` for the euro.
  """

  @type t :: %__MODULE__{
          code: String.t() | nil,
          name: String.t() | nil,
          name_plural: String.t() | nil,
          symbol: String.t() | nil,
          symbol_native: String.t() | nil,
          decimal_digits: non_neg_integer() | nil,
          cash_decimal_digits: non_neg_integer() | nil
        }

  defstruct [
    :code,
    :name,
    :name_plural,
    :symbol,
    :symbol_native,
    :decimal_digits,
    :cash_decimal_digits
  ]
end
