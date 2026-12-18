defmodule RzeczywiscieWeb.DealsLiveTest do
  use RzeczywiscieWeb.ConnCase, async: false
  import Phoenix.LiveViewTest

  alias Rzeczywiscie.RealEstate
  alias Rzeczywiscie.RealEstate.{DealScorer, PriceHistory, Property}
  alias Rzeczywiscie.Repo

  setup do
    # Deals are cached per filter; start every test with an empty cache
    for {{Rzeczywiscie.Cache, _} = key, _} <- :persistent_term.get(), do: :persistent_term.erase(key)
    :ok
  end

  defp insert(attrs) do
    id = System.unique_integer([:positive])
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    Repo.insert!(
      struct!(
        %Property{
          source: "olx",
          external_id: "deal-#{id}",
          title: "Listing #{id}",
          url: "https://example.com/#{id}",
          price: Decimal.new(500_000),
          area_sqm: Decimal.new(50),
          currency: "PLN",
          city: "Kraków",
          district: "Podgórze",
          voivodeship: "małopolskie",
          transaction_type: "sprzedaż",
          property_type: "mieszkanie",
          active: true,
          last_seen_at: now
        },
        attrs
      )
    )
  end

  defp analyzed(attrs) do
    insert(Map.merge(%{llm_analyzed_at: DateTime.utc_now() |> DateTime.truncate(:second), llm_summary: "Read"}, attrs))
  end

  defp price_change(property, pct, days_ago) do
    Repo.insert!(%PriceHistory{
      property_id: property.id,
      price: property.price,
      currency: "PLN",
      change_percentage: Decimal.from_float(pct),
      detected_at: DateTime.utc_now() |> DateTime.add(-days_ago, :day) |> DateTime.truncate(:second)
    })
  end

  defp misread_row(property, price, pct) do
    %PriceHistory{
      property_id: property.id,
      price: Decimal.new(price),
      currency: "PLN",
      change_percentage: Decimal.from_float(pct)
    }
  end

  defp hours_ago(n), do: DateTime.utc_now() |> DateTime.add(-n, :hour) |> DateTime.truncate(:second)

  test "old addresses lead to the Deals page", %{conn: conn} do
    assert redirected_to(get(conn, "/hot-deals")) == "/deals"
    assert redirected_to(get(conn, "/llm-results")) == "/deals?view=ai"
  end

  test "every view loads with nothing in the database", %{conn: conn} do
    for view <- ["scored", "ai", "drops", "nonsense"] do
      {:ok, live, _html} = live(conn, "/deals?view=#{view}")
      assert render(live) =~ "k-empty"
    end
  end

  test "AI filters narrow the list, show as chips and can be removed", %{conn: conn} do
    analyzed(%{title: "Strong flat", llm_investment_score: 9})
    analyzed(%{title: "Weak flat", llm_investment_score: 3, llm_red_flags: ["no_land_register"]})
    insert(%{title: "Unread flat"})

    {:ok, view, _html} = live(conn, "/deals?view=ai")
    html = render(view)
    assert html =~ "Strong flat"
    assert html =~ "Weak flat"
    refute html =~ "Unread flat"

    view |> element("#deal-filter-form-ai") |> render_change(%{"score" => "8", "bogus" => "x"})
    html = render(view)
    assert html =~ "Strong flat"
    refute html =~ "Weak flat"
    assert has_element?(view, ".k-chips button", "Score 8 to 10")

    view |> element(".k-chips button", "Score 8 to 10") |> render_click()
    assert render(view) =~ "Weak flat"

    # Text in a number field is no filter, not a crash
    view |> element("#deal-filter-form-ai") |> render_change(%{"price_min" => "abc", "red_flags" => "true"})
    html = render(view)
    assert html =~ "Weak flat"
    refute html =~ "Strong flat"
  end

  test "a filter with fixed choices ignores any other value", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/deals")
    view |> element("#deal-filter-form-scored") |> render_change(%{"offer" => "made up", "min_points" => "7"})
    refute has_element?(view, ".k-chips button")

    view |> element("#deal-filter-form-scored") |> render_change(%{"offer" => "wynajem"})
    assert has_element?(view, ".k-chips button", "Rent")
  end

  test "price drops show the cut and the price before it", %{conn: conn} do
    [title: "Cheaper flat", price: Decimal.new(450_000)] |> Map.new() |> insert() |> price_change(-10.0, 1)

    {:ok, view, _html} = live(conn, "/deals?view=drops")
    html = render(view)
    assert html =~ "−10.0%"
    assert html =~ "500\u00A0000\u00A0zł"
  end

  test "a price that went back up is no drop", %{conn: conn} do
    misread = insert(%{title: "Misread flat", price: Decimal.new(430_000)})
    Repo.insert!(%PriceHistory{misread_row(misread, 138_000, -67.9) | detected_at: hours_ago(5)})
    Repo.insert!(%PriceHistory{misread_row(misread, 430_000, 211.6) | detected_at: hours_ago(2)})

    # The correction itself can be missing from the history
    unrecorded = insert(%{title: "Unrecorded flat", price: Decimal.new(430_000)})
    Repo.insert!(%PriceHistory{misread_row(unrecorded, 138_000, -67.9) | detected_at: hours_ago(5)})

    {:ok, view, _html} = live(conn, "/deals?view=drops")
    html = render(view)
    refute html =~ "Misread flat"
    refute html =~ "Unrecorded flat"
    assert RealEstate.get_properties_with_price_drops(7) == []
    assert RealEstate.recent_price_drops([misread.id, unrecorded.id]) == %{}

    score = DealScorer.score_property(misread)
    assert score.scores.price_drop == 0
  end

  test "scored deals and drops stay in Kraków, and so do the averages", %{conn: conn} do
    old_town = %{district: "Stare Miasto", price: Decimal.new(1_000_000)}
    for _ <- 1..4, do: insert(old_town)
    insert(Map.merge(old_town, %{title: "Kraków bargain", price: Decimal.new(500_000)}))
    insert(Map.merge(old_town, %{title: "No city bargain", city: nil, price: Decimal.new(500_000)}))

    elsewhere = %{title: "Wrocław bargain", city: "Wrocław", voivodeship: "dolnośląskie", price: Decimal.new(100_000)}
    old_town |> Map.merge(elsewhere) |> insert() |> price_change(-10.0, 1)

    {:ok, view, _html} = live(conn, "/deals")
    html = render(view)
    assert html =~ "Kraków bargain"
    assert html =~ "No city bargain"
    refute html =~ "Wrocław bargain"
    # (4 x 1 000 000 + 2 x 500 000) / 6
    assert html =~ "833\u00A0333\u00A0zł"

    {:ok, view, _html} = live(conn, "/deals?view=drops")
    refute render(view) =~ "Wrocław bargain"
  end

  test "new listings get a median without resetting the others" do
    for _ <- 1..10, do: insert(%{})
    old = insert(%{price_vs_median: 99, price_median_n: 10})
    new = insert(%{price: Decimal.new(400_000)})

    RealEstate.update_price_positions(only_missing: true)
    assert Repo.reload(new).price_vs_median == -20
    assert Repo.reload(old).price_vs_median == 99

    RealEstate.update_price_positions()
    assert Repo.reload(old).price_vs_median == 0
  end

  test "recent_price_drops uses only the latest change, recent and believable" do
    dropped = insert(%{price: Decimal.new(450_000)})
    price_change(dropped, -10.0, 1)
    raised = insert(%{})
    price_change(raised, -5.0, 5)
    price_change(raised, 4.0, 1)
    old = insert(%{})
    price_change(old, -10.0, 30)
    broken = insert(%{})
    price_change(broken, -95.0, 1)

    ids = Enum.map([dropped, raised, old, broken], & &1.id)
    assert RealEstate.recent_price_drops(ids) == %{dropped.id => 50_000}
    assert RealEstate.recent_price_drops([]) == %{}
  end
end
