defmodule Rzeczywiscie.RealEstate do
  @moduledoc """
  The RealEstate context - manages property listings with real-time updates.
  """

  import Ecto.Query, warn: false
  require Logger
  alias Rzeczywiscie.Repo
  alias Rzeczywiscie.RealEstate.Property
  alias Rzeczywiscie.RealEstate.Voivodeships
  alias Rzeczywiscie.RealEstate.PriceHistory
  alias Rzeczywiscie.RealEstate.Favorite
  alias Rzeczywiscie.Services.Jev

  @topic "real_estate"

  @doc """
  Subscribe to real estate updates.
  """
  def subscribe do
    Phoenix.PubSub.subscribe(Rzeczywiscie.PubSub, @topic)
  end

  @doc """
  Broadcast property updates to all subscribed clients.
  """
  def broadcast_property(property, event) do
    Phoenix.PubSub.broadcast(
      Rzeczywiscie.PubSub,
      @topic,
      {event, property}
    )
  end

  @doc """
  List all active properties with optional filters.

  ## Options
    * `:search` - Full-text search in title and description
    * `:city` - Filter by city
    * `:min_price` - Minimum price
    * `:max_price` - Maximum price
    * `:min_area` - Minimum area in sqm
    * `:max_area` - Maximum area in sqm
    * `:rooms` - Filter by number of rooms
    * `:source` - Filter by source (olx, otodom, etc.)
    * `:voivodeship` - Filter by voivodeship (name or slug, e.g. "podkarpackie")
    * `:transaction_type` - Filter by transaction type (sprzedaż, wynajem)
    * `:property_type` - Filter by property type (mieszkanie, dom, etc.)
    * `:sort_by` - Column to sort by (default: "inserted_at")
    * `:sort_direction` - Sort direction "asc" or "desc" (default: "desc")
    * `:limit` - Limit results (default: 100)
    * `:offset` - Offset for pagination (default: 0)
  """
  def list_properties(opts \\ []) do
    sort_by = Keyword.get(opts, :sort_by, "inserted_at")
    sort_direction = Keyword.get(opts, :sort_direction, "desc")

    opts
    |> filter_query()
    |> apply_sorting(sort_by, sort_direction)
    |> limit(^Keyword.get(opts, :limit, 100))
    |> offset(^Keyword.get(opts, :offset, 0))
    |> Repo.all()
  end

  @doc """
  Count properties matching filters.
  """
  def count_properties(opts \\ []) do
    opts
    |> filter_query()
    |> Repo.aggregate(:count)
  end

  @doc """
  Build the listing query for a set of filters, without sorting or pagination.

  Alerts run off this so a saved search matches exactly what the equivalent
  filter on the listing page shows - there is one definition of "matching".
  """
  def filter_query(opts \\ []) do
    Property
    |> maybe_only_active(opts)
    |> apply_filters(opts)
  end

  # admin passes include_inactive: true; everything else sees active only
  defp maybe_only_active(query, opts) do
    if Keyword.get(opts, :include_inactive, false) do
      query
    else
      where(query, [p], p.active == true)
    end
  end

  defp apply_filters(query, opts) do
    Enum.reduce(opts, query, fn
      {:search, search}, query when is_binary(search) and search != "" ->
        # Full-text search in title and description
        search_term = "%#{search}%"
        where(query, [p], ilike(p.title, ^search_term) or ilike(p.description, ^search_term))

      {:city, city}, query when is_binary(city) and city != "" ->
        where(query, [p], ilike(p.city, ^"%#{city}%"))

      {:voivodeship, voivodeship}, query when is_binary(voivodeship) and voivodeship != "" ->
        # Accept either the stored name ("małopolskie") or the ASCII slug
        case Voivodeships.normalize(voivodeship) do
          nil -> query
          name -> where(query, [p], p.voivodeship == ^name)
        end

      {:min_price, min}, query when is_number(min) ->
        where(query, [p], p.price >= ^min)

      {:max_price, max}, query when is_number(max) ->
        where(query, [p], p.price <= ^max)

      {:min_area, min}, query when is_number(min) ->
        where(query, [p], p.area_sqm >= ^min)

      {:max_area, max}, query when is_number(max) ->
        where(query, [p], p.area_sqm <= ^max)

      {:rooms, rooms}, query when is_integer(rooms) ->
        # For "5+", match 5 or more rooms
        if rooms >= 5 do
          where(query, [p], p.rooms >= ^rooms)
        else
          where(query, [p], p.rooms == ^rooms)
        end

      {:source, source}, query when is_binary(source) and source != "" ->
        where(query, [p], p.source == ^source)

      {:transaction_type, type}, query when is_binary(type) and type != "" ->
        # Include properties with matching type OR unknown (nil) type
        where(query, [p], p.transaction_type == ^type or is_nil(p.transaction_type))

      {:property_type, type}, query when is_binary(type) and type != "" ->
        # Include properties with matching type OR unknown (nil) type
        where(query, [p], p.property_type == ^type or is_nil(p.property_type))

      # Yes/no answers stored by Services.Jev. A listing Jev hasn't answered
      # matches neither way, so it waits instead of passing a "no" check.
      {:jev_yes, ids}, query when is_list(ids) ->
        Enum.reduce(ids, query, fn id, query ->
          where(query, [p], fragment("(?->'answers'->?::text->>'noul')::float >= ?", p.jev_signals, ^id, ^Jev.yes_threshold()))
        end)

      {:jev_no, ids}, query when is_list(ids) ->
        Enum.reduce(ids, query, fn id, query ->
          where(query, [p], fragment("(?->'answers'->?::text->>'noul')::float < ?", p.jev_signals, ^id, ^Jev.yes_threshold()))
        end)

      {:has_coordinates, true}, query ->
        where(query, [p], not is_nil(p.latitude) and not is_nil(p.longitude))

      _other, query ->
        query
    end)
  end

  defp apply_sorting(query, column, direction) do
    alias Rzeczywiscie.AirQuality.Cache
    
    # Convert direction string to atom
    direction_atom = case direction do
      "asc" -> :asc
      "desc" -> :desc
      _ -> :desc
    end

    # Handle special case for price_per_sqm (calculated field)
    cond do
      column == "price_per_sqm" ->
        case direction_atom do
          :asc ->
            order_by(query, [p], [asc_nulls_last: fragment("CASE WHEN ? > 0 THEN ? / ? ELSE NULL END", p.area_sqm, p.price, p.area_sqm)])
          :desc ->
            order_by(query, [p], [desc_nulls_last: fragment("CASE WHEN ? > 0 THEN ? / ? ELSE NULL END", p.area_sqm, p.price, p.area_sqm)])
        end

      column == "aqi" ->
        # Join with AQI cache table and sort by aqi value
        query = query
        |> join(:left, [p], c in Cache, on: fragment("ROUND(?::numeric, 2)", p.latitude) == c.lat and fragment("ROUND(?::numeric, 2)", p.longitude) == c.lng)
        
        case direction_atom do
          :asc ->
            order_by(query, [p, c], [asc_nulls_last: c.aqi])
          :desc ->
            order_by(query, [p, c], [desc_nulls_last: c.aqi])
        end

      true ->
        # Convert string column to atom, defaulting to :inserted_at if invalid
        column_atom = try do
          String.to_existing_atom(column)
        rescue
          ArgumentError -> :inserted_at
        end

        # Apply ordering with NULL handling (NULLs last for both directions)
        case direction_atom do
          :asc ->
            order_by(query, [p], [asc_nulls_last: field(p, ^column_atom)])
          :desc ->
            order_by(query, [p], [desc_nulls_last: field(p, ^column_atom)])
        end
    end
  end

  @doc """
  Highest property id currently stored, or 0 when there are none.

  Alerts use this as a watermark so a new saved search starts from the listings
  that arrive after it, not the existing database.
  """
  def max_property_id do
    Repo.aggregate(Property, :max, :id) || 0
  end

  @doc "Highest id among the listings first seen more than `days` days ago."
  def max_property_id(days) when is_integer(days) do
    Repo.one(from p in Property, where: p.inserted_at < ago(^days, "day"), select: max(p.id)) || 0
  end

  @doc """
  Get a single property by ID.
  """
  def get_property(id) do
    Repo.get(Property, id)
  end

  @doc """
  Get a property by source and external_id.
  """
  def get_property_by_external_id(source, external_id) do
    Repo.get_by(Property, source: source, external_id: external_id)
  end

  @doc """
  Get a property by URL.
  """
  def get_property_by_url(url) do
    Repo.get_by(Property, url: url)
  end

  @doc """
  Create a new property or update if exists.
  This is the main function called by scrapers.
  Checks for duplicates by both source+external_id and URL to prevent duplicates.
  Automatically geocodes using cached district coordinates if available.
  """
  def upsert_property(attrs) do
    require Logger
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    attrs = Map.put(attrs, :last_seen_at, now)
    
    # Auto-geocode if district is cached and no coordinates yet
    attrs = maybe_auto_geocode(attrs)

    # Check for existing property by source+external_id OR by URL
    existing =
      get_property_by_external_id(attrs.source, attrs.external_id) ||
      get_property_by_url(attrs.url)

    case existing do
      nil ->
        Logger.info("Creating new property: #{attrs.external_id} (URL: #{String.slice(attrs.url, 0, 50)}...)")
        create_property(attrs)

      property ->
        Logger.info("Updating existing property: ID #{property.id}, external_id: #{attrs.external_id}")
        # Also auto-geocode existing properties if they don't have coordinates
        attrs = if is_nil(property.latitude), do: maybe_auto_geocode(attrs), else: attrs
        update_property(property, hold_unlikely_price(property, attrs))
    end
  end

  # Portals now and then report a price far from the real one and correct it by
  # the next visit. A price less than half or more than double the saved one is
  # therefore kept aside, and saved only when a later scrape reports it again.
  @confirm_price_after_seconds 3600

  defp hold_unlikely_price(%Property{price: old} = property, %{price: new} = attrs)
       when not is_nil(old) and not is_nil(new) do
    ratio = Decimal.to_float(new) / max(Decimal.to_float(old), 0.01)

    if ratio >= 0.5 and ratio <= 2 do
      attrs
    else
      now = System.system_time(:second)
      price = new |> Decimal.normalize() |> Decimal.to_string(:normal)

      case (property.raw_data || %{})["unconfirmed_price"] do
        %{"price" => ^price, "since" => since} when now - since >= @confirm_price_after_seconds ->
          attrs

        held ->
          since = if held["price"] == price, do: held["since"], else: now
          Logger.warning("Property ##{property.id}: unlikely price #{price} (saved: #{old}), waiting for a second scrape")

          raw_data = Map.put(attrs[:raw_data] || %{}, "unconfirmed_price", %{"price" => price, "since" => since})
          Map.merge(attrs, %{price: old, raw_data: raw_data})
      end
    end
  end

  defp hold_unlikely_price(_property, attrs), do: attrs
  
  # Automatically add coordinates from cached district data
  defp maybe_auto_geocode(attrs) do
    alias Rzeczywiscie.Services.Geocoding
    
    has_coords? = Map.get(attrs, :latitude) || Map.get(attrs, "latitude")
    district = Map.get(attrs, :district) || Map.get(attrs, "district")
    city = Map.get(attrs, :city) || Map.get(attrs, "city")
    voivodeship = Map.get(attrs, :voivodeship) || Map.get(attrs, "voivodeship")
    has_street? = case Map.get(attrs, :street) || Map.get(attrs, "street") do
      nil -> false
      "" -> false
      s when is_binary(s) -> String.length(s) > 3
      _ -> false
    end
    
    # Only auto-geocode if: no coordinates, has district, no specific street, district is cached
    cond do
      has_coords? -> 
        attrs
        
      !district || district == "" ->
        attrs
        
      has_street? ->
        # Has street address - let manual geocoding handle it for precision
        attrs
        
      Geocoding.district_cached?(district, voivodeship) ->
        # Use cached district coordinates (FREE, instant)
        case Geocoding.geocode_property(%{district: district, street: nil, city: city, voivodeship: voivodeship}) do
          {:ok, %{lat: lat, lng: lng}} ->
            require Logger
            Logger.debug("Auto-geocoded property in #{district} from cache")
            attrs
            |> Map.put(:latitude, lat)
            |> Map.put(:longitude, lng)
          _ ->
            attrs
        end
        
      true ->
        attrs
    end
  end

  @doc """
  Create a new property and broadcast it.
  """
  def create_property(attrs) do
    %Property{}
    |> Property.changeset(attrs)
    |> Repo.insert()
    |> case do
      {:ok, property} ->
        broadcast_property(property, :property_created)
        {:ok, property}

      error ->
        error
    end
  end

  @doc """
  Update a property and broadcast if changed.
  """
  def update_property(%Property{} = property, attrs) do
    # Save and record the price change together: a history row without the saved
    # price (or the other way round) shows up as a price drop that never happened
    Repo.transaction(fn ->
      with {:ok, updated} <- property |> Property.changeset(attrs) |> Repo.update(),
           {:ok, _} <- track_price_change(property, updated.price) do
        updated
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
    |> case do
      {:ok, updated_property} ->
        broadcast_property(updated_property, :property_updated)
        {:ok, updated_property}

      error ->
        error
    end
  end

  @doc """
  Mark properties as inactive if not seen recently.
  This should be run periodically (e.g., daily) to clean up old listings.
  Default threshold is 96 hours (4 days).
  """
  def mark_stale_properties_inactive(hours_ago \\ 96) do
    cutoff = DateTime.utc_now() |> DateTime.add(-hours_ago * 3600, :second)

    from(p in Property,
      where: p.active == true and p.last_seen_at < ^cutoff
    )
    |> Repo.update_all(set: [active: false])
  end

  @doc """
  Fix misclassified transaction types based on price ranges.
  
  - Sale listings with price < 30,000 zł are likely rentals
  - Rent listings with price > 100,000 zł are likely sales
  
  Returns {:ok, %{sales_to_rent: count, rent_to_sales: count}}
  """
  def fix_misclassified_transaction_types do
    # Sales that should be rentals (price < 30,000 zł)
    {sales_to_rent, _} = from(p in Property,
      where: p.active == true and
             p.transaction_type == "sprzedaż" and
             not is_nil(p.price) and
             p.price < ^Decimal.new("30000")
    )
    |> Repo.update_all(set: [transaction_type: "wynajem"])

    # Rentals that should be sales (price > 100,000 zł)
    {rent_to_sales, _} = from(p in Property,
      where: p.active == true and
             p.transaction_type == "wynajem" and
             not is_nil(p.price) and
             p.price > ^Decimal.new("100000")
    )
    |> Repo.update_all(set: [transaction_type: "sprzedaż"])

    {:ok, %{sales_to_rent: sales_to_rent, rent_to_sales: rent_to_sales}}
  end

  @doc """
  Backfill missing districts from city field and URL.
  
  Tries multiple strategies:
  1. Extract from city field if format is "Kraków, Podgórze"
  2. Extract from URL if it contains district name (e.g. /krakow-podgorze/)
  
  Returns count of updated properties.
  """
  def backfill_districts_from_city do
    require Logger
    alias Rzeczywiscie.Scrapers.ExtractionHelpers
    
    # Find ALL properties with empty district
    properties = Repo.all(
      from p in Property,
        where: p.active == true and
               (is_nil(p.district) or p.district == ""),
        limit: 500
    )
    
    Logger.info("Found #{length(properties)} properties missing district")
    
    updated_count = Enum.reduce(properties, 0, fn property, count ->
      # Strategy 1: Try to extract from city field (if "Kraków, Podgórze" format)
      district_from_city = case property.city do
        nil -> nil
        city ->
          case String.split(city, ",", parts: 2) do
            [_base, district_part] -> 
              d = String.trim(district_part)
              if d != "", do: d, else: nil
            _ -> nil
          end
      end
      
      # Strategy 2: Try to extract from URL
      district_from_url = ExtractionHelpers.extract_krakow_district(property.url)
      
      # Strategy 3: Try to extract from title
      district_from_title = ExtractionHelpers.extract_krakow_district(property.title)
      
      # Use first available
      district = district_from_city || district_from_url || district_from_title
      
      if district && district != "" do
        case Repo.update(Property.changeset(property, %{district: district})) do
          {:ok, _} -> 
            count + 1
          {:error, _} -> 
            count
        end
      else
        count
      end
    end)
    
    Logger.info("Backfilled #{updated_count} districts")
    updated_count
  end
  
  @doc """
  Count properties missing district that we might be able to fill.
  Counts all properties with empty district (we'll try URL/title extraction).
  """
  def count_missing_districts do
    Repo.aggregate(
      from(p in Property,
        where: p.active == true and
               (is_nil(p.district) or p.district == "")),
      :count, :id
    )
  end
  
  @doc """
  Backfill missing cities from district information.
  
  For properties with a known Kraków district but no city, sets city to "Kraków".
  This is useful after scraping when district was extracted from URL but city wasn't.
  
  Returns count of updated properties.
  """
  def backfill_cities_from_districts do
    require Logger
    alias Rzeczywiscie.Scrapers.ExtractionHelpers
    
    # Find properties with district but no city
    properties = Repo.all(
      from p in Property,
        where: p.active == true and
               (is_nil(p.city) or p.city == "") and
               not is_nil(p.district) and p.district != "",
        limit: 500
    )
    
    Logger.info("Found #{length(properties)} properties with district but no city")
    
    updated_count = Enum.reduce(properties, 0, fn property, count ->
      # Try to infer city from district
      inferred_city = ExtractionHelpers.infer_city_from_district(property.district)
      
      if inferred_city && inferred_city != "" do
        case Repo.update(Property.changeset(property, %{city: inferred_city})) do
          {:ok, _} -> 
            count + 1
          {:error, _} -> 
            count
        end
      else
        count
      end
    end)
    
    Logger.info("Backfilled #{updated_count} cities from districts")
    updated_count
  end
  
  @doc """
  Count properties that have district but missing city.
  These are candidates for city backfill.
  """
  def count_missing_cities_with_district do
    Repo.aggregate(
      from(p in Property,
        where: p.active == true and
               (is_nil(p.city) or p.city == "") and
               not is_nil(p.district) and p.district != ""),
      :count, :id
    )
  end
  
  @doc """
  Preview misclassified listings without fixing them.
  Returns counts of properties that would be reclassified.
  """
  def preview_misclassified_transaction_types do
    sales_to_rent = from(p in Property,
      where: p.active == true and
             p.transaction_type == "sprzedaż" and
             not is_nil(p.price) and
             p.price < ^Decimal.new("30000")
    )
    |> Repo.aggregate(:count, :id)

    rent_to_sales = from(p in Property,
      where: p.active == true and
             p.transaction_type == "wynajem" and
             not is_nil(p.price) and
             p.price > ^Decimal.new("100000")
    )
    |> Repo.aggregate(:count, :id)

    %{sales_to_rent: sales_to_rent, rent_to_sales: rent_to_sales}
  end

  @doc """
  Clear obviously invalid prices (likely room counts extracted as prices).
  
  Prices under 100 PLN are clearly errors (room counts like "2 zł", "3 zł").
  These are set to nil so they can be re-scraped properly.
  
  Returns {:ok, count} where count is the number of properties fixed.
  """
  def clear_invalid_prices do
    # Prices under 100 PLN are clearly room counts or extraction errors
    {count, _} = from(p in Property,
      where: p.active == true and
             not is_nil(p.price) and
             p.price < ^Decimal.new("100")
    )
    |> Repo.update_all(set: [price: nil])

    {:ok, count}
  end

  @doc """
  Preview properties with invalid prices.
  Returns count of properties that would be fixed.
  """
  def preview_invalid_prices do
    from(p in Property,
      where: p.active == true and
             not is_nil(p.price) and
             p.price < ^Decimal.new("100"),
      select: %{
        id: p.id,
        title: p.title,
        price: p.price,
        transaction_type: p.transaction_type
      }
    )
    |> Repo.all()
  end

  @doc """
  Clear descriptions that contain CSS, JS, metadata tables, or other garbage content.
  """
  def clear_bad_descriptions do
    alias Rzeczywiscie.Scrapers.ExtractionHelpers
    
    # Get properties with bad descriptions
    bad_props = from(p in Property,
      where: p.active == true and not is_nil(p.description)
    )
    |> Repo.all()
    |> Enum.filter(fn p ->
      desc = p.description || ""
      
      # Use centralized detection from ExtractionHelpers
      ExtractionHelpers.is_css_content?(desc) or
        ExtractionHelpers.is_navigation_content?(desc) or
        ExtractionHelpers.is_otodom_metadata?(desc) or
        # Too many special characters (minified code)
        (String.length(String.replace(desc, ~r/[a-zA-ZąćęłńóśźżĄĆĘŁŃÓŚŹŻ0-9\s.,!?;:\-–—'"„""]/u, "")) / max(String.length(desc), 1) > 0.15)
    end)
    
    # Clear them and reset LLM analysis
    count = Enum.reduce(bad_props, 0, fn prop, acc ->
      updates = %{
        description: nil,
        llm_analyzed_at: nil,  # Reset so it can be re-analyzed
        llm_summary: nil,
        llm_score: nil,
        llm_investment_score: nil
      }
      case Repo.update(Property.changeset(prop, updates)) do
        {:ok, _} -> acc + 1
        {:error, _} -> acc
      end
    end)
    
    {:ok, count}
  end

  @doc """
  Delete a property.
  """
  def delete_property(%Property{} = property) do
    Repo.delete(property)
  end

  @doc """
  Find potential duplicate properties based on URL.
  Returns a list of duplicate groups where each group contains properties with the same URL.
  """
  def find_duplicate_properties do
    query = """
    SELECT url, array_agg(id ORDER BY inserted_at) as property_ids, COUNT(*) as count
    FROM properties
    WHERE url IS NOT NULL
    GROUP BY url
    HAVING COUNT(*) > 1
    ORDER BY count DESC
    """

    Ecto.Adapters.SQL.query!(Repo, query, [])
    |> Map.get(:rows)
    |> Enum.map(fn [url, ids, count] ->
      %{url: url, property_ids: ids, count: count}
    end)
  end

  @doc """
  Remove duplicate properties, keeping only the oldest one (first inserted).
  Returns the number of duplicates removed.
  """
  def remove_duplicate_properties do
    require Logger
    duplicates = find_duplicate_properties()

    removed_count =
      Enum.reduce(duplicates, 0, fn %{url: url, property_ids: ids}, acc ->
        # Keep the first (oldest) property, delete the rest
        [_keep_id | delete_ids] = ids

        Logger.info("Removing #{length(delete_ids)} duplicate(s) for URL: #{String.slice(url, 0, 60)}...")

        from(p in Property, where: p.id in ^delete_ids)
        |> Repo.delete_all()
        |> elem(0)
        |> Kernel.+(acc)
      end)

    Logger.info("Removed #{removed_count} duplicate properties")
    {:ok, removed_count}
  end

  @doc """
  Get statistics about properties.
  """
  def get_statistics do
    %{
      total: Repo.aggregate(Property, :count),
      active: from(p in Property, where: p.active == true) |> Repo.aggregate(:count),
      by_source: get_count_by_source(),
      avg_price: get_average_price(),
      avg_area: get_average_area()
    }
  end

  defp get_count_by_source do
    from(p in Property,
      where: p.active == true,
      group_by: p.source,
      select: {p.source, count(p.id)}
    )
    |> Repo.all()
    |> Map.new()
  end

  defp get_average_price do
    from(p in Property,
      where: p.active == true and not is_nil(p.price),
      select: avg(p.price)
    )
    |> Repo.one()
    |> case do
      nil -> Decimal.new(0)
      avg -> avg
    end
  end

  defp get_average_area do
    from(p in Property,
      where: p.active == true and not is_nil(p.area_sqm),
      select: avg(p.area_sqm)
    )
    |> Repo.one()
    |> case do
      nil -> Decimal.new(0)
      avg -> avg
    end
  end

  @doc """
  Recompute price_vs_median / price_median_n for all active properties.

  Medians are zł/m² over the FULL archive (including delisted listings),
  grouped by (district, property_type, transaction_type) with a city-level
  fallback for listings without a district match. Requires >= 10 comparable
  listings; same outlier bounds as the stats page.

  Runs as one SQL pass per level - call it from a worker, not per request.

  With `only_missing: true` it keeps existing values and fills in listings that
  have none yet. Scrapers do this, so new listings don't wait for the full pass.
  """
  def update_price_positions(opts \\ []) do
    # One transaction, so nobody sees the moment when all values are cleared
    {:ok, result} = Repo.transaction(fn -> do_update_price_positions(opts) end, timeout: 60_000)
    result
  end

  defp do_update_price_positions(opts) do
    # ponytail: no size buckets - zł/m² already normalizes size; add area
    # bands to the GROUP BY if medians prove too coarse
    bounds = """
    p.price IS NOT NULL AND p.area_sqm > 0
      AND ((p.transaction_type = 'sprzedaż' AND p.price BETWEEN 30000 AND 50000000)
        OR (p.transaction_type = 'wynajem' AND p.price BETWEEN 300 AND 100000))
    """

    unless opts[:only_missing] do
      {:ok, _} =
        Repo.query(
          "UPDATE properties SET price_vs_median = NULL, price_median_n = NULL WHERE active = true"
        )
    end

    update_for_level = fn location_col ->
      {:ok, %{num_rows: n}} =
        Repo.query("""
        WITH medians AS (
          SELECT #{location_col} AS loc, property_type, transaction_type,
                 percentile_cont(0.5) WITHIN GROUP (ORDER BY price::float / area_sqm::float) AS median_sqm,
                 count(*) AS n
          FROM properties p
          WHERE #{location_col} IS NOT NULL AND #{location_col} != '' AND #{bounds}
          GROUP BY 1, 2, 3
          HAVING count(*) >= 10
        )
        UPDATE properties p
        SET price_vs_median = ROUND(((p.price::float / p.area_sqm::float) / m.median_sqm - 1) * 100),
            price_median_n = m.n
        FROM medians m
        WHERE p.active = true AND p.price_vs_median IS NULL
          AND p.#{location_col} = m.loc
          AND p.property_type = m.property_type
          AND p.transaction_type = m.transaction_type
          AND #{bounds}
        """)

      n
    end

    by_district = update_for_level.("district")
    by_city = update_for_level.("city")

    %{by_district: by_district, by_city: by_city}
  end

  # Price History functions

  @doc """
  Create a price history record for a property.
  """
  def create_price_history(attrs) do
    %PriceHistory{}
    |> PriceHistory.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Get price history for a property.
  """
  def get_price_history(property_id, opts \\ []) do
    limit = Keyword.get(opts, :limit, 50)

    from(ph in PriceHistory,
      where: ph.property_id == ^property_id,
      order_by: [desc: ph.detected_at],
      limit: ^limit
    )
    |> Repo.all()
  end

  @doc """
  Get the latest price for a property.
  """
  def get_latest_price(property_id) do
    from(ph in PriceHistory,
      where: ph.property_id == ^property_id,
      order_by: [desc: ph.detected_at, desc: ph.id],
      limit: 1
    )
    |> Repo.one()
  end

  @doc """
  Active listings joined (as `:drop`) with their latest price change, where that
  change is a fall since `cutoff` and the listing still has the lower price.

  Scrapes sometimes read a wrong price and correct it at the next visit. That
  leaves a large fall in the history although nothing got cheaper, so a fall
  counts only while it is the last change. Falls of 70% or more are data errors.
  Rows with a change of 0 are first sightings, or old repeats of the same price.
  """
  def current_price_drops(cutoff) do
    latest =
      from(ph in PriceHistory,
        where: ph.detected_at >= ^cutoff and ph.change_percentage != 0,
        distinct: ph.property_id,
        order_by: [asc: ph.property_id, desc: ph.detected_at, desc: ph.id]
      )

    from(p in Property,
      join: ph in subquery(latest),
      as: :drop,
      on: ph.property_id == p.id and ph.price == p.price,
      where: p.active == true and ph.change_percentage < 0 and ph.change_percentage > -70
    )
  end

  @doc """
  How much each of these properties got cheaper at its latest price change,
  as `%{property_id => amount}`. Only changes from the last `days` count.
  """
  def recent_price_drops(property_ids, days \\ 14) do
    cutoff = DateTime.add(DateTime.utc_now(), -days, :day)

    cutoff
    |> current_price_drops()
    |> where([p], p.id in ^property_ids)
    |> select([p, drop: ph], {p.id, ph.price, ph.change_percentage})
    |> Repo.all()
    |> Map.new(fn {id, price, change} ->
      price = Decimal.to_float(price)
      # change is (new - old) / old, so old is new / (1 + change)
      {id, round(price / (1 + Decimal.to_float(change) / 100) - price)}
    end)
  end

  @doc """
  Track price change for a property.
  Called when a property is updated.
  """
  def track_price_change(%Property{} = property, new_price) do
    # Decimal.equal?, because 430000.00 and 430000 are different structs
    if property.price && new_price && not Decimal.equal?(property.price, new_price) do
      old_price = Decimal.to_float(property.price)
      new_price_float = Decimal.to_float(new_price)

      # The column holds at most 999.99; anything larger is a corrected error
      change_pct = min((new_price_float - old_price) / old_price * 100, 999.99) |> Decimal.from_float()

      price_per_sqm =
        if property.area_sqm && Decimal.compare(property.area_sqm, 0) == :gt do
          Decimal.div(new_price, property.area_sqm)
        else
          nil
        end

      create_price_history(%{
        property_id: property.id,
        price: new_price,
        price_per_sqm: price_per_sqm,
        currency: property.currency || "PLN",
        change_percentage: change_pct,
        detected_at: DateTime.utc_now()
      })
    else
      {:ok, :no_change}
    end
  end

  @doc """
  Get properties with recent price drops.
  """
  def get_properties_with_price_drops(days_ago \\ 7) do
    cutoff = DateTime.utc_now() |> DateTime.add(-days_ago * 24 * 3600, :second)
    
    # Minimum prices to filter out garbage data
    min_rent_price = Decimal.new("200")     # Min 200 PLN for rent
    min_sale_price = Decimal.new("30000")   # Min 30k PLN for sale
    min_history_price = Decimal.new("500")  # History price should be reasonable

    from([p, drop: ph] in current_price_drops(cutoff),
      where: not is_nil(p.transaction_type) and
             # Current price must meet minimum for transaction type
             ((p.transaction_type == "wynajem" and p.price >= ^min_rent_price) or
              (p.transaction_type == "sprzedaż" and p.price >= ^min_sale_price) or
              (p.transaction_type not in ["wynajem", "sprzedaż"] and p.price >= ^min_history_price)) and
             # History price should also be reasonable (not room counts like "2 zł")
             ph.price >= ^min_history_price,
      order_by: [asc: ph.change_percentage],
      select: {p, ph}
    )
    |> Repo.all()
  end

  # LLM Analysis functions

  @doc """
  Get properties that haven't been analyzed by LLM yet.
  """
  def get_properties_for_llm_analysis(limit \\ 50) do
    from(p in Property,
      where: p.active == true and 
             is_nil(p.llm_analyzed_at) and
             not is_nil(p.title) and
             p.title != "",
      order_by: [desc: p.inserted_at],
      limit: ^limit
    )
    |> Repo.all()
  end
  
  @doc """
  Update a property with LLM analysis results.
  """
  def update_llm_analysis(property_id, signals) when is_map(signals) do
    case get_property(property_id) do
      nil -> {:error, :not_found}
      property ->
        alias Rzeczywiscie.Services.LLMAnalyzer
        
        attrs = %{
          llm_urgency: signals.urgency || 0,
          llm_condition: to_string(signals.condition || "unknown"),
          llm_motivation: to_string(signals.seller_motivation || "unknown"),
          llm_red_flags: signals.red_flags || [],
          llm_positive_signals: signals.positive_signals || [],
          llm_score: LLMAnalyzer.calculate_signal_score(signals),
          llm_analyzed_at: DateTime.utc_now()
        }
        
        property
        |> Property.llm_changeset(attrs)
        |> Repo.update()
    end
  end
  
  @doc """
  Count properties that have been analyzed by LLM.
  """
  def count_llm_analyzed do
    from(p in Property,
      where: p.active == true and not is_nil(p.llm_analyzed_at)
    )
    |> Repo.aggregate(:count, :id)
  end
  
  @doc """
  Count properties pending LLM analysis.
  """
  def count_pending_llm_analysis do
    from(p in Property,
      where: p.active == true and 
             is_nil(p.llm_analyzed_at) and
             not is_nil(p.title) and
             p.title != ""
    )
    |> Repo.aggregate(:count, :id)
  end

  # Favorites functions

  @doc """
  Add a property to favorites.
  """
  def add_favorite(property_id, user_id, opts \\ []) do
    attrs = %{
      property_id: property_id,
      user_id: user_id,
      notes: Keyword.get(opts, :notes),
      alert_on_price_drop: Keyword.get(opts, :alert_on_price_drop, true)
    }

    %Favorite{}
    |> Favorite.changeset(attrs)
    |> Repo.insert(on_conflict: :nothing)
  end

  @doc """
  Remove a property from favorites.
  """
  def remove_favorite(property_id, user_id) do
    from(f in Favorite,
      where: f.property_id == ^property_id and f.user_id == ^user_id
    )
    |> Repo.delete_all()
  end

  @doc """
  Update notes on a favorite.
  """
  def update_favorite_notes(favorite_id, notes) do
    case Repo.get(Favorite, favorite_id) do
      nil ->
        {:error, :not_found}

      favorite ->
        favorite
        |> Favorite.changeset(%{notes: notes})
        |> Repo.update()
    end
  end

  @doc """
  Get all favorites for a user.
  """
  def list_favorites(user_id) do
    from(f in Favorite,
      join: p in Property,
      on: f.property_id == p.id,
      where: f.user_id == ^user_id and p.active == true,
      order_by: [desc: f.inserted_at],
      preload: [property: p]
    )
    |> Repo.all()
  end

  @doc """
  Check if a property is favorited by a user.
  """
  def is_favorited?(property_id, user_id) do
    from(f in Favorite,
      where: f.property_id == ^property_id and f.user_id == ^user_id
    )
    |> Repo.exists?()
  end

  @doc """
  Get all favorited property IDs for a user as a MapSet (for efficient lookups).
  This is much faster than calling is_favorited? for each property (avoids N+1 queries).
  """
  def get_favorited_property_ids(user_id) do
    from(f in Favorite,
      where: f.user_id == ^user_id,
      select: f.property_id
    )
    |> Repo.all()
    |> MapSet.new()
  end

  @doc """
  Get count of favorites for a user.
  """
  def count_favorites(user_id) do
    from(f in Favorite,
      where: f.user_id == ^user_id
    )
    |> Repo.aggregate(:count)
  end
end
