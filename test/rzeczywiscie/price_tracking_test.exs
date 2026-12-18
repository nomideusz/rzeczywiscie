defmodule Rzeczywiscie.PriceTrackingTest do
  use Rzeczywiscie.DataCase, async: false
  import Ecto.Query

  alias Rzeczywiscie.RealEstate
  alias Rzeczywiscie.RealEstate.{PriceHistory, Property}
  alias Rzeczywiscie.Workers.PriceTrackerWorker

  defp scrape(price, attrs \\ %{}) do
    {:ok, property} =
      %{
        source: "otodom",
        external_id: "track-1",
        title: "Tracked flat",
        url: "https://example.com/track-1",
        price: Decimal.new(price),
        currency: "PLN",
        area_sqm: Decimal.new(50),
        transaction_type: "sprzedaż",
        property_type: "mieszkanie",
        city: "Kraków",
        raw_data: %{scraped_at: "now"}
      }
      |> Map.merge(attrs)
      |> RealEstate.upsert_property()

    Repo.reload(property)
  end

  defp history(property) do
    Repo.all(
      from(ph in PriceHistory,
        where: ph.property_id == ^property.id,
        order_by: ph.id,
        select: {ph.price, ph.change_percentage}
      )
    )
    |> Enum.map(fn {price, change} -> {Decimal.to_integer(Decimal.round(price)), Decimal.to_float(change)} end)
  end

  defp price(property), do: Decimal.to_integer(Decimal.round(property.price))

  # As if the held price had first been seen `hours` ago
  defp age_held_price(property, hours) do
    raw = update_in(property.raw_data, ["unconfirmed_price", "since"], &(&1 - hours * 3600))
    Repo.update_all(from(p in Property, where: p.id == ^property.id), set: [raw_data: raw])
  end

  test "scraping the same price again records nothing" do
    scrape("430000")
    assert history(scrape("430000")) == []
  end

  test "a real drop stays a drop after the next scrapes" do
    scrape("430000")
    scrape("400000")
    property = scrape("400000")
    # Rows like this one were written at every scrape before
    {:ok, _} = RealEstate.create_price_history(%{property_id: property.id, price: property.price, change_percentage: Decimal.new(0), detected_at: DateTime.add(DateTime.utc_now(), 60)})

    assert %{} = drops = RealEstate.recent_price_drops([property.id])
    assert_in_delta drops[property.id], 30_000, 50
  end

  test "a misread price is held back and never becomes a drop" do
    scrape("430000")
    assert price(scrape("138030")) == 430_000
    # Twice in one scrape is still one sighting
    property = scrape("138030")
    assert price(property) == 430_000

    property = scrape("430000")
    assert price(property) == 430_000
    refute property.raw_data["unconfirmed_price"]
    assert history(property) == []
  end

  test "other fields are saved while a price is held back" do
    scrape("430000")
    assert scrape("138030", %{title: "New title"}).title == "New title"
  end

  test "a large change is saved when a later scrape confirms it, also above 1000%" do
    scrape("5000")
    "430000" |> scrape() |> age_held_price(6)
    property = scrape("430000")

    assert price(property) == 430_000
    assert history(property) == [{430_000, 999.99}]
  end

  test "a failed save records no price change" do
    property = scrape("430000")
    assert {:error, %Ecto.Changeset{}} = RealEstate.update_property(property, %{price: Decimal.new(400_000), title: ""})
    assert history(property) == []
  end

  test "the tracker records a change that the history missed" do
    property = scrape("430000")
    :ok = PriceTrackerWorker.perform(%Oban.Job{})
    Repo.update_all(from(p in Property, where: p.id == ^property.id), set: [price: Decimal.new(387_000)])
    :ok = PriceTrackerWorker.perform(%Oban.Job{})
    :ok = PriceTrackerWorker.perform(%Oban.Job{})

    assert history(property) == [{430_000, 0.0}, {387_000, -10.0}]
  end
end
