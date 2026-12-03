defmodule Claper.WeddingAwardsTest do
  use ExUnit.Case, async: true

  alias Claper.WeddingAwards

  @text """
  # comment
  CSU AWARDS
  Google baba - Rajesh Kankaria, Sandeep Bhutoria, Other

  TOSHNIWAL
  Manuhaar Award - Madan dadu, madan dadu, madan dadu
  Lad kod Award -
  """

  test "parses groups, nominees and the Other flag" do
    assert [
             %{
               group: "CSU",
               title: "Google baba",
               nominees: ["Rajesh Kankaria", "Sandeep Bhutoria"],
               other?: true
             },
             %{
               group: "TOSHNIWAL",
               title: "Manuhaar Award",
               nominees: ["Madan dadu", "madan dadu", "madan dadu"],
               other?: false
             },
             %{group: "TOSHNIWAL", title: "Lad kod Award", nominees: [], other?: true}
           ] = WeddingAwards.parse(@text)
  end

  test "titles carry the group label" do
    [csu, manuhaar | _] = WeddingAwards.parse(@text)
    assert WeddingAwards.poll_title(csu) == "CSU · Google baba"
    assert WeddingAwards.poll_title(manuhaar) == "Toshniwal · Manuhaar Award"
  end

  test "choices keep nominees as written and add non-nominated members for Other" do
    [csu, manuhaar, lad_kod] = WeddingAwards.parse(@text)
    members = ["sandeep bhutoria", "Kishan Binani", "Dinesh Baid", "Dinesh Baid", "atul Rathi"]

    assert WeddingAwards.choices(csu, members) ==
             ["Rajesh Kankaria", "Sandeep Bhutoria", "atul Rathi", "Dinesh Baid", "Kishan Binani"]

    # No "Other": members are not added; duplicate nominees are kept (the joke).
    assert WeddingAwards.choices(manuhaar, members) == ["Madan dadu", "madan dadu", "madan dadu"]
    # No nominees: dropdown only.
    assert WeddingAwards.choices(lad_kod, ["b", "A"]) == ["A", "b"]
  end
end
