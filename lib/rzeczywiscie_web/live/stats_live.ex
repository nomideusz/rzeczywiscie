defmodule RzeczywiscieWeb.StatsLive do
  use RzeczywiscieWeb, :live_view
  import RzeczywiscieWeb.Layouts, only: [app: 1]
  import RzeczywiscieWeb.ListingComponents
  require Logger
  import Ecto.Query
  alias Rzeczywiscie.Repo
  alias Rzeczywiscie.RealEstate
  alias Rzeczywiscie.RealEstate.Property
  alias Rzeczywiscie.RealEstate.Voivodeships

  # Stale threshold in hours (4 days)
  @stale_hours 96

  # Stats only change when scrapers run; a short cache absorbs the double
  # (dead + connected) mount and repeat visitors. Refresh button bypasses it.
  @stats_cache_ttl_ms 60_000

  defp cached(key, fun), do: Rzeczywiscie.Cache.fetch({__MODULE__, key}, @stats_cache_ttl_ms, fun)
  defp cache_put(key, val), do: Rzeczywiscie.Cache.put({__MODULE__, key}, val)
  
  @impl true
  def mount(_params, _session, socket) do
    socket =
      socket
      |> assign(:region, nil)
      |> assign(:city_property_type, "mieszkanie")
      |> assign(:city_transaction_type, "sprzedaż")
      |> assign(:property_types, get_property_types())
      |> assign(:selected_property_type, "mieszkanie")
      |> assign(:selected_transaction_type, "all")
      |> assign(:min_area, nil)
      |> assign(:max_area, nil)
      |> assign(:min_rooms, nil)
      |> assign(:max_rooms, nil)
      |> assign(:sort_by, "sale_count")
      |> assign(:sort_dir, :desc)

    {:ok, socket}
  end

  # ?region=<slug> scopes the whole page; anything unknown means all regions
  @impl true
  def handle_params(params, _uri, socket) do
    {:noreply,
     socket
     |> assign(:page_title, "Stats, Kruk")
     |> assign(:region, Voivodeships.normalize(params["region"]))
     |> load_stats(&cached/2)}
  end

  defp load_stats(socket, fetch) do
    a = socket.assigns
    region = a.region

    socket
    |> assign(:stats, fetch.({:stats, region}, fn -> calculate_stats(region) end))
    |> assign(:market, fetch.({:market, region}, fn -> calculate_market_stats(region) end))
    |> assign(:region_stats, if(region, do: [], else: fetch.(:regions, &calculate_region_stats/0)))
    |> assign(:city_medians, fetch.({:medians, region, a.city_property_type, a.city_transaction_type}, fn ->
      calculate_city_medians(region, a.city_property_type, a.city_transaction_type)
    end))
    |> assign(:filtered_district_prices, fetch.(district_key(a), fn ->
      calculate_filtered_district_prices(region, a.selected_property_type, a.selected_transaction_type,
        a.min_area, a.max_area, a.min_rooms, a.max_rooms)
    end))
    |> assign(:expanded_district, nil)
    |> assign(:district_properties, [])
    |> assign(:last_updated, DateTime.utc_now())
    |> sort_filtered_prices()
  end

  defp district_key(a),
    do: {:districts, a.region, a.selected_property_type, a.selected_transaction_type, a.min_area, a.max_area, a.min_rooms, a.max_rooms}

  defp fresh(key, fun), do: cache_put(key, fun.())

  @impl true
  def render(assigns) do
    ~H"""
    <.app flash={@flash} current_path={@current_path}>
      <h1 class="sr-only">Stats</h1>

      <section class="k-bar is-plain" aria-label="Region">
        <p class="k-count">Updated {ago(@last_updated)}</p>
        <div class="k-tools flex-wrap">
          <nav id="region-picker" class="k-switch is-wrap" aria-label="Region">
            <.link patch={~p"/stats"} aria-current={@region == nil && "true"}>All regions</.link>
            <.link
              :for={v <- Voivodeships.all()}
              patch={~p"/stats?region=#{v.slug}"}
              aria-current={@region == v.name && "true"}
            >
              {v.label}
            </.link>
          </nav>
          <button type="button" class="k-btn" phx-click="refresh_stats">Refresh</button>
        </div>
      </section>

      <.section title={if @region, do: Voivodeships.get(@region).label, else: "All regions"}>
        <dl class="k-figs">
          <.fig lead label="Active listings" hint={"of #{group(@stats.total_properties)} tracked"} value={group(@stats.active_properties)} />
          <.fig label="Added today" hint="last 24 hours" value={group(@stats.added_today)} />
          <.fig label="On the map" hint={"#{Float.round(@stats.geocoded_percentage, 1)}% of active"} value={group(@stats.geocoded_count)} />
          <.fig label="With air quality" hint={"#{Float.round(@stats.aqi_percentage, 1)}% of those on the map"} value={group(@stats.aqi_count)} />
          <.fig label="Stale" hint="not seen for 4 days" value={group(@stats.stale_count)} />
        </dl>
        <p :if={@stats.stale_count > 0} class="k-note mt-7">
          Stale listings become inactive soon: {Enum.map_join(@stats.stale_by_source, ", ", fn {source, count} ->
            "#{source_name(source)} #{group(count)}"
          end)}.
        </p>
      </.section>

      <.section :if={@region_stats != []} id="region-comparison" title="Regions">
        <:note>
          Medians for apartments over every listing ever tracked, without extreme prices. Choose a region to see only its
          numbers.
        </:note>
        <div class="k-wide">
          <table class="k-grid">
            <thead>
              <tr>
                <th>Region</th>
                <th class="is-num">Active</th>
                <th class="is-num">Tracked</th>
                <th class="is-num">New in 24 h</th>
                <th class="is-num">Sale, zł/m²</th>
                <th class="is-num">Rent, zł</th>
                <th class="is-num">Days on market</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={r <- @region_stats}>
                <td><.link patch={~p"/stats?region=#{r.slug}"} class="k-link">{r.label}</.link></td>
                <td class="is-num">{group(r.active)}</td>
                <td class="is-num text-mid">{group(r.total)}</td>
                <td class="is-num">{group(r.added_24h)}</td>
                <td class="is-num font-semibold">{group(r.sale_sqm)}</td>
                <td class="is-num font-semibold">{group(r.rent)}</td>
                <td class="is-num">{if r.days_on_market, do: round(r.days_on_market), else: "—"}</td>
              </tr>
            </tbody>
          </table>
        </div>
      </.section>

      <.section title="Prices over time">
        <:note>
          Monthly medians for apartments<span :if={@market.tracked_since}> since {Calendar.strftime(@market.tracked_since, "%b %Y")}</span>, without extreme prices.
        </:note>
        <div class="grid gap-10 min-[1181px]:grid-cols-2">
          <div :for={
            {title, rows, unit} <- [
              {"Sale price", @market.monthly_sale, "zł/m²"},
              {"Monthly rent", @market.monthly_rent, "zł"}
            ]
          }>
            <h3>{title}, {unit}</h3>
            <.trend_chart rows={rows} unit={unit} label={"#{title}, median by month"} />
            <details :if={rows != []} class="k-more">
              <summary>Show as a table</summary>
              <table class="k-grid mt-2 max-w-sm">
                <thead>
                  <tr><th>Month</th><th class="is-num">Median, {unit}</th><th class="is-num">Listings</th></tr>
                </thead>
                <tbody>
                  <tr :for={row <- Enum.reverse(rows)}>
                    <td>{short_month(row.month)}</td>
                    <td class="is-num font-semibold">{group(row.value)}</td>
                    <td class="is-num text-mid">{group(row.count)}</td>
                  </tr>
                </tbody>
              </table>
            </details>
          </div>
        </div>
      </.section>

      <.section title="New listings per month">
        <:note>
          <span class="flex flex-wrap gap-x-4">
            <span><span class="k-key" style={"background: #{source_color("olx")}"}></span>OLX</span>
            <span><span class="k-key" style={"background: #{source_color("otodom")}"}></span>Otodom</span>
            <span :if={Enum.any?(@market.monthly_volume, &(&1.other > 0))}>
              <span class="k-key" style={"background: #{source_color("other")}"}></span>Other
            </span>
          </span>
        </:note>
        <div class="grid gap-10 min-[1181px]:grid-cols-2">
          <.volume_chart rows={@market.monthly_volume} />
          <div>
            <h3>Last 7 days</h3>
            <.columns
              label="New listings per day"
              bars={
                for day <- Enum.sort_by(@stats.recent_activity, & &1.date) do
                  %{
                    label: String.slice(day.date, 5, 5),
                    total: day.total,
                    parts: [{day.olx, source_color("olx")}, {day.otodom, source_color("otodom")}]
                  }
                end
              }
            />
          </div>
        </div>
      </.section>

      <.section title="Time on the market">
        <:note>Median days from first seen to gone, over {plural(@market.delisted_count, "listing")} no longer online.</:note>
        <p :if={map_size(@market.velocity) == 0} class="text-mid">
          Nothing has gone offline yet. This fills in as listings expire.
        </p>
        <div :if={map_size(@market.velocity) > 0} class="grid gap-10 min-[1181px]:grid-cols-2">
          <dl class="k-figs">
            <.fig
              :for={key <- ["sprzedaż", "wynajem"]}
              label={offer_name(key)}
              hint={if v = @market.velocity[key], do: "#{group(v.count)} gone", else: "no data yet"}
              value={if v = @market.velocity[key], do: "#{round(v.median_days)} days", else: "—"}
            />
          </dl>
          <table class="k-grid">
            <tbody>
              <tr :for={v <- @market.velocity_by_type}>
                <td>{type_name(v.key)}</td>
                <td class="is-num font-semibold">{round(v.median_days)} days</td>
                <td class="is-num text-mid">{group(v.count)}</td>
              </tr>
            </tbody>
          </table>
        </div>
      </.section>

      <.section title="Prices by city">
        <:note>
          Medians over every listing ever tracked, for cities with at least 10: {@city_medians
          |> Enum.map(& &1.count)
          |> Enum.sum()
          |> group()} listings in {length(@city_medians)} cities.
        </:note>
        <div class="k-pick">
          <.choice
            label="Type"
            event="city_property_type"
            current={@city_property_type}
            options={for type <- ["mieszkanie", "dom", "działka", "lokal użytkowy", "pokój", "garaż"], do: {type, type_name(type)}}
          />
          <.choice
            label="Offer"
            event="city_transaction_type"
            current={@city_transaction_type}
            options={[{"sprzedaż", "Sale"}, {"wynajem", "Rent"}]}
          />
        </div>
        <p :if={@city_medians == []} class="text-mid">No city has 10 or more of these listings. Try another type.</p>
        <div :if={@city_medians != []} class="k-scroll" tabindex="0" role="region" aria-label="Prices by city">
          <table class="k-grid">
            <thead>
              <tr>
                <th>City</th>
                <th class="is-num">Median zł/m²</th>
                <th class="is-num">Median price, zł</th>
                <th class="is-num">Listings</th>
                <th class="w-1/3"></th>
              </tr>
            </thead>
            <tbody>
              <tr :for={c <- @city_medians}>
                <td class="font-semibold">{c.city}</td>
                <td class="is-num font-semibold">{group(c.median_sqm)}</td>
                <td class="is-num">{group(c.median_price)}</td>
                <td class="is-num text-mid">{group(c.count)}</td>
                <td class="pl-4"><.meter pct={round(c.median_sqm / hd(@city_medians).median_sqm * 100)} /></td>
              </tr>
            </tbody>
          </table>
        </div>
      </.section>

      <.section title="Prices by district">
        <:note>
          Every listing ever tracked, including those now offline. Sales from 30 000 zł to 50 million zł, rents from 300 zł to
          100 000 zł. Open a district to see its listings.
        </:note>
        <div class="k-pick">
          <.choice
            label="Type"
            event="filter_property_type"
            current={@selected_property_type}
            options={for {type, count} <- @property_types, do: {type, "#{type_name(type)} #{group(count)}"}}
          />
          <.choice
            label="Offer"
            event="filter_transaction_type"
            current={@selected_transaction_type}
            options={[{"all", "Both"}, {"sprzedaż", "Sale"}, {"wynajem", "Rent"}]}
          />
          <.choice
            label="Rooms"
            event="filter_rooms"
            param="rooms"
            current={rooms_choice(@min_rooms, @max_rooms)}
            options={[{"clear", "Any"}, {"1", "1"}, {"2", "2"}, {"3", "3"}, {"4+", "4+"}]}
          />
          <.choice
            label="Area, m²"
            event="set_area_preset"
            param="preset"
            current={area_choice(@min_area, @max_area)}
            options={[{"clear", "Any"}, {"small", "20–40"}, {"medium", "40–60"}, {"large", "60–100"}]}
          />
          <form id="district-area" phx-change="filter_area" phx-submit="filter_area" class="flex gap-2">
            <label class="k-label">
              From, m² <input type="number" min="0" name="min_area" value={@min_area} placeholder="Any" phx-debounce="400" class="k-input !w-24" />
            </label>
            <label class="k-label">
              To, m² <input type="number" min="0" name="max_area" value={@max_area} placeholder="Any" phx-debounce="400" class="k-input !w-24" />
            </label>
          </form>
        </div>

        <p :if={@filtered_district_prices == []} class="text-mid">No listings match. Try a wider area or any number of rooms.</p>
        <div :if={@filtered_district_prices != []} class="k-wide overflow-x-auto">
          <table class="k-grid">
            <thead>
              <tr :if={@selected_transaction_type == "all"}>
                <td></td>
                <th colspan="5" scope="colgroup" class="pl-9 !font-semibold !text-ink">Sale</th>
                <th colspan="5" scope="colgroup" class="pl-9 !font-semibold !text-ink">Rent</th>
              </tr>
              <tr>
                <th
                  :for={{column, label} <- district_columns(@selected_transaction_type)}
                  scope="col"
                  class={[column != "district" && "is-num", column in ["sale_count", "rent_count"] && "pl-9"]}
                  aria-sort={district_sort(column, @sort_by, @sort_dir)}
                >
                  <button type="button" phx-click="sort_prices" phx-value-column={column}>
                    {label}<.icon
                      :if={@sort_by == column}
                      name={if @sort_dir == :desc, do: "hero-arrow-down-mini", else: "hero-arrow-up-mini"}
                      class="ml-0.5 size-3.5"
                    />
                  </button>
                </th>
              </tr>
            </thead>
            <tbody>
              <%= for item <- @filtered_district_prices do %>
                <tr>
                  <td>
                    <button
                      type="button"
                      class="inline-flex items-baseline gap-1 text-left font-semibold"
                      phx-click="toggle_district"
                      phx-value-district={item.district}
                      aria-expanded={to_string(@expanded_district == item.district)}
                    >
                      <.icon
                        name="hero-chevron-right-mini"
                        class={["size-4 shrink-0 self-center transition-transform", @expanded_district == item.district && "rotate-90"]}
                      />
                      {item.district}
                    </button>
                  </td>
                  <%= for s <- if(item.mode == :both, do: [item.sale, item.rent], else: [item.stats]) do %>
                    <td class={["is-num text-mid", item.mode == :both && "pl-9"]}>{group(s.count)}</td>
                    <td class="is-num font-semibold">{short(s.avg_price)}</td>
                    <td class="is-num">{short(s.min_price)}</td>
                    <td class="is-num">{short(s.max_price)}</td>
                    <td class="is-num">{short(s.avg_per_sqm)}</td>
                  <% end %>
                </tr>
                <tr :if={@expanded_district == item.district} class="hover:!bg-transparent">
                  <td colspan={if item.mode == :both, do: 11, else: 6}>
                    <.district_listings properties={@district_properties} district={item.district} />
                  </td>
                </tr>
              <% end %>
            </tbody>
          </table>
        </div>
      </.section>

      <.section title="Average asking prices">
        <:note>Active listings that give both a price and an area.</:note>
        <div class="grid gap-10">
          <div :for={{title, s} <- [{"Sale", @stats.sale_price_stats}, {"Rent", @stats.rent_price_stats}]}>
            <h3>{title}</h3>
            <p :if={s.count == 0} class="text-mid">No listings with a price and an area yet.</p>
            <dl :if={s.count > 0} class="k-figs">
              <.fig label="Average price, zł" hint={"over #{plural(s.count, "listing")}"} value={short(s.avg_price)} />
              <.fig label="Average zł/m²" value={group(s.avg_price_per_sqm)} />
              <.fig label="Lowest, zł" value={short(s.min_price)} />
              <.fig label="Highest, zł" value={short(s.max_price)} />
            </dl>
          </div>
        </div>
      </.section>

      <.section title="What is listed">
        <div class="grid gap-10 min-[861px]:grid-cols-3">
          <div>
            <h3>Sources</h3>
            <table class="k-grid">
              <tbody>
                <tr :for={{source, count} <- @stats.by_source}>
                  <td>{source_name(source)}</td>
                  <td class="is-num font-semibold">{group(count)}</td>
                  <td class="is-num text-mid">{share(count, @stats.active_properties)}%</td>
                </tr>
              </tbody>
            </table>
          </div>
          <div>
            <h3>Cities with most listings</h3>
            <table class="k-grid">
              <tbody>
                <tr :for={{city, count} <- Enum.take(@stats.top_cities, 5)}>
                  <td>{city || "Not given"}</td>
                  <td class="is-num font-semibold">{group(count)}</td>
                </tr>
              </tbody>
            </table>
          </div>
          <div>
            <h3>Number of rooms</h3>
            <p :if={@stats.room_distribution == []} class="text-mid">No listing gives its rooms yet.</p>
            <.columns
              :if={@stats.room_distribution != []}
              label="Listings by number of rooms"
              bars={for {rooms, count} <- @stats.room_distribution, do: %{label: rooms, total: count, parts: [{count, source_color("olx")}]}}
            />
          </div>
        </div>
      </.section>

      <.section title="How complete the data is">
        <:note>
          {group(@stats.complete_data)} active listings ({share(@stats.complete_data, @stats.active_properties)}%) have all four.
        </:note>
        <table class="k-grid">
          <tbody>
            <tr :for={
              {name, count, missing} <- [
                {"Price", @stats.with_price, @stats.missing_price},
                {"Area", @stats.with_area, @stats.missing_area},
                {"Rooms", @stats.with_rooms, @stats.missing_rooms},
                {"Location", @stats.geocoded_count, @stats.missing_location}
              ]
            }>
              <td class="font-semibold">{name}</td>
              <td class="w-1/3"><.meter pct={share(count, @stats.active_properties)} /></td>
              <td class="is-num font-semibold">{round(share(count, @stats.active_properties))}%</td>
              <td class="is-num">{group(count)}</td>
              <td class="is-num text-mid">{group(missing)} missing</td>
            </tr>
          </tbody>
        </table>
      </.section>

      <.section :if={@stats.price_drops != []} title="Recent price drops">
        <:note>
          Last 7 days. The largest ones are under <.link href={~p"/deals?view=drops"} class="k-link">Deals</.link>.
        </:note>
        <div class="k-wide overflow-x-auto">
          <table class="k-grid">
            <thead>
              <tr>
                <th>Property</th>
                <th>City</th>
                <th class="is-num">New price, zł</th>
                <th class="is-num">Change</th>
                <th class="is-num">Date</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={{property, history} <- @stats.price_drops}>
                <td class="font-semibold">
                  <a class="k-title !text-[15px]" href={property.url} target="_blank" rel="noopener">{property.title}</a>
                </td>
                <td>{property.city || "—"}</td>
                <td class="is-num">{group(history.price)}</td>
                <td class="is-num font-semibold">{signed(history.change_percentage |> Decimal.to_float() |> Float.round(1))}</td>
                <td class="is-num text-mid">{Calendar.strftime(history.detected_at, "%Y-%m-%d")}</td>
              </tr>
            </tbody>
          </table>
        </div>
      </.section>
    </.app>
    """
  end

  defp share(count, total), do: Float.round(count / max(total, 1) * 100, 1)

  defp short(nil), do: "—"
  defp short(%Decimal{} = price), do: price |> Decimal.to_float() |> axis_number()

  defp rooms_choice(nil, nil), do: "clear"
  defp rooms_choice(4, nil), do: "4+"
  defp rooms_choice(n, n), do: to_string(n)
  defp rooms_choice(_, _), do: nil

  defp area_choice(nil, nil), do: "clear"
  defp area_choice(20, 40), do: "small"
  defp area_choice(40, 60), do: "medium"
  defp area_choice(60, 100), do: "large"
  defp area_choice(_, _), do: nil

  defp district_sort(column, column, :desc), do: "descending"
  defp district_sort(column, column, _), do: "ascending"
  defp district_sort(_, _, _), do: "none"

  defp district_columns("all") do
    [{"district", "District"}] ++
      for kind <- ["sale", "rent"],
          {column, label} <- [{"count", "Listings"}, {"avg", "Average"}, {"min", "Lowest"}, {"max", "Highest"}, {"sqm", "zł/m²"}] do
        {"#{kind}_#{column}", label}
      end
  end

  defp district_columns(_) do
    [{"district", "District"}, {"count", "Listings"}, {"avg", "Average, zł"}, {"min", "Lowest, zł"}, {"max", "Highest, zł"}, {"sqm", "Average zł/m²"}]
  end

  attr :label, :string, required: true
  attr :bars, :list, required: true, doc: "maps of label, total and parts: [{count, color}]"

  # Small column chart with the number printed on every column
  defp columns(assigns) do
    assigns = assign(assigns, :max, assigns.bars |> Enum.map(& &1.total) |> Enum.max(fn -> 1 end) |> max(1))

    ~H"""
    <ul class="flex items-end gap-1.5" aria-label={@label}>
      <li :for={bar <- @bars} class="min-w-0 flex-1 text-center">
        <span class="text-[13px] font-semibold">{group(bar.total)}</span>
        <span class="mt-1 flex flex-col-reverse gap-px" style={"height: #{max(round(bar.total / @max * 120), 1)}px"}>
          <span :for={{count, color} <- bar.parts} :if={count > 0} class="block min-h-px" style={"flex: #{count}; background: #{color}"}></span>
        </span>
        <span class="mt-1.5 block text-[13px] text-mid">{bar.label}</span>
      </li>
    </ul>
    """
  end

  # --- SVG chart components (no JS deps; hover via native <title> tooltips) ---

  # ponytail: native SVG <title> tooltips instead of a JS crosshair layer;
  # upgrade to a Svelte chart component if richer interaction is ever needed

  @chart_w 560
  @chart_h 200
  @pad_l 64
  @pad_r 10
  @trend_pad_r 74
  @pad_t 12
  @pad_b 24

  defp trend_chart(assigns) do
    rows = assigns.rows
    plot_w = @chart_w - @pad_l - @trend_pad_r
    plot_h = @chart_h - @pad_t - @pad_b

    if length(rows) < 2 do
      ~H"""
      <p class="text-mid">Needs at least two months of listings.</p>
      """
    else
      vals = Enum.map(rows, & &1.value)
      {vmin, vmax} = {Enum.min(vals), Enum.max(vals)}
      span = max(vmax - vmin, max(vmax * 0.05, 1.0))
      dmin = vmin - span * 0.1
      dmax = vmax + span * 0.1

      n = length(rows)
      dx = plot_w / (n - 1)

      pts =
        rows
        |> Enum.with_index()
        |> Enum.map(fn {r, i} ->
          %{
            x: Float.round(@pad_l + i * dx, 1),
            y: Float.round(@pad_t + plot_h - (r.value - dmin) / (dmax - dmin) * plot_h, 1),
            row: r
          }
        end)

      ticks =
        Enum.map(1..3, fn i ->
          v = dmin + (dmax - dmin) * i / 4
          %{y: Float.round(@pad_t + plot_h - i / 4 * plot_h, 1), label: group(v)}
        end)

      # label at most 6 months, counted back from the latest so labels never touch
      step = max(ceil((n - 1) / 5), 1)
      x_labels =
        pts
        |> Enum.with_index()
        |> Enum.filter(fn {_, i} -> rem(n - 1 - i, step) == 0 end)
        |> Enum.map(fn {pt, _} -> pt end)

      last = List.last(pts)

      assigns =
        assign(assigns,
          pts: pts,
          poly: Enum.map_join(pts, " ", &"#{&1.x},#{&1.y}"),
          ticks: ticks,
          x_labels: x_labels,
          last: last,
          baseline_y: @pad_t + plot_h
        )

      ~H"""
      <div class="k-chart"><svg viewBox="0 0 560 200" role="img" aria-label={@label}>
        <%= for tick <- @ticks do %>
          <line x1="64" y1={tick.y} x2="486" y2={tick.y} stroke="#e4e6ea" stroke-width="1" />
          <text x="58" y={tick.y + 4} text-anchor="end" fill="#5b606b"><%= tick.label %></text>
        <% end %>
        <line x1="64" y1={@baseline_y} x2="486" y2={@baseline_y} stroke="#b9bdc5" stroke-width="1" />
        <%= for pt <- @x_labels do %>
          <text x={pt.x} y="194" text-anchor="middle" fill="#5b606b"><%= short_month(pt.row.month) %></text>
        <% end %>
        <polyline points={@poly} fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round" stroke-linecap="round" />
        <%= for pt <- @pts do %>
          <g>
            <circle cx={pt.x} cy={pt.y} r="9" fill="transparent">
              <title><%= "#{short_month(pt.row.month)}: #{group(pt.row.value)} #{@unit} (#{pt.row.count} listings)" %></title>
            </circle>
            <circle cx={pt.x} cy={pt.y} r="2.5" fill="currentColor" pointer-events="none" />
          </g>
        <% end %>
        <text x={@last.x + 9} y={@last.y + 4} fill="#0d0f14" font-weight="700">
          {group(@last.row.value)}
        </text>
      </svg></div>
      """
    end
  end

  defp volume_chart(assigns) do
    rows = assigns.rows
    plot_w = @chart_w - @pad_l - @pad_r
    plot_h = @chart_h - @pad_t - @pad_b

    if rows == [] do
      ~H"""
      <p class="text-mid">No listings yet.</p>
      """
    else
      n = length(rows)
      band = plot_w / n
      bar_w = Float.round(max(band * 0.7, 2.0), 1)
      vmax = rows |> Enum.map(&(&1.olx + &1.otodom + &1.other)) |> Enum.max() |> max(1)

      bars =
        rows
        |> Enum.with_index()
        |> Enum.map(fn {r, i} ->
          x = Float.round(@pad_l + i * band + (band - bar_w) / 2, 1)
          # stacked segments bottom-up with a 2px surface gap between them
          segments =
            [{r.olx, "olx"}, {r.otodom, "otodom"}, {r.other, "other"}]
            |> Enum.reject(fn {count, _} -> count == 0 end)

          {rects, _} =
            Enum.map_reduce(segments, @pad_t + plot_h, fn {count, source}, y_bottom ->
              h = count / vmax * plot_h
              {%{x: x, y: Float.round(y_bottom - h, 1), h: Float.round(max(h - 2, 1.0), 1), source: source, count: count},
               y_bottom - h}
            end)

          %{x: x, month: r.month, total: r.olx + r.otodom + r.other, rects: rects}
        end)

      step = max(ceil((n - 1) / 5), 1)

      x_labels =
        bars
        |> Enum.with_index()
        |> Enum.filter(fn {_, i} -> rem(n - 1 - i, step) == 0 end)
        |> Enum.map(fn {b, _} -> b end)

      ticks =
        Enum.map(1..3, fn i ->
          %{
            y: Float.round(@pad_t + plot_h - i / 4 * plot_h, 1),
            label: group(vmax * i / 4)
          }
        end)

      assigns =
        assign(assigns, bars: bars, bar_w: bar_w, ticks: ticks, x_labels: x_labels, baseline_y: @pad_t + plot_h)

      ~H"""
      <div class="k-chart"><svg viewBox="0 0 560 200" role="img" aria-label="New listings per month by source">
        <%= for tick <- @ticks do %>
          <line x1="64" y1={tick.y} x2="550" y2={tick.y} stroke="#e4e6ea" stroke-width="1" />
          <text x="58" y={tick.y + 4} text-anchor="end" fill="#5b606b"><%= tick.label %></text>
        <% end %>
        <line x1="64" y1={@baseline_y} x2="550" y2={@baseline_y} stroke="#b9bdc5" stroke-width="1" />
        <%= for bar <- @bars do %>
          <g>
            <%= for rect <- bar.rects do %>
              <rect x={rect.x} y={rect.y} width={@bar_w} height={rect.h} rx="1" fill={source_color(rect.source)} />
            <% end %>
            <rect x={bar.x} y="12" width={@bar_w} height="164" fill="transparent">
              <title><%= "#{short_month(bar.month)}: #{bar.total} listings (#{Enum.map_join(bar.rects, ", ", &"#{source_name(&1.source)} #{&1.count}")})" %></title>
            </rect>
          </g>
        <% end %>
        <%= for bar <- @x_labels do %>
          <text x={bar.x + @bar_w / 2} y="194" text-anchor="middle" fill="#5b606b"><%= short_month(bar.month) %></text>
        <% end %>
      </svg></div>
      """
    end
  end

  # Tones far enough apart to tell stacked bars from each other
  defp source_color("olx"), do: "#0d0f14"
  defp source_color("otodom"), do: "#9399a4"
  defp source_color(_), do: "#d3d6dc"

  defp axis_number(v) when is_number(v) do
    cond do
      v >= 1_000_000 -> "#{Float.round(v / 1_000_000, 1)}M"
      v >= 10_000 -> "#{round(v / 1000)}k"
      v >= 1_000 -> "#{Float.round(v / 1000, 1)}k"
      true -> "#{round(v)}"
    end
  end

  defp axis_number(_), do: "—"

  @month_names ~w(Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec)
  defp short_month(<<year::binary-4, "-", mm::binary-2>>) do
    "#{Enum.at(@month_names, String.to_integer(mm) - 1)} '#{String.slice(year, 2, 2)}"
  end

  defp short_month(other), do: other

  attr :properties, :list, required: true
  attr :district, :string, required: true

  defp district_listings(assigns) do
    ~H"""
    <p :if={@properties == []} class="py-3 text-mid">No listings in {@district} match.</p>
    <div :if={@properties != []} class="k-scroll pb-5 pl-5" tabindex="0" role="region" aria-label={"Listings in #{@district}"}>
      <table class="k-grid">
        <thead>
          <tr>
            <th>{@district}, {length(@properties)} shown, 20 at most</th>
            <th>Offer</th>
            <th class="is-num">Price, zł</th>
            <th class="is-num">m²</th>
            <th class="is-num">Rooms</th>
            <th class="is-num">zł/m²</th>
            <th>Source</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={p <- @properties}>
            <td>
              <a href={p.url} target="_blank" rel="noopener" class="font-semibold hover:underline">{p.title}</a>
              <span :if={p[:active] == false} class="k-tag is-soft inline-block">Offline</span>
            </td>
            <td class="whitespace-nowrap">{offer_name(p.transaction_type)}</td>
            <td class="is-num font-semibold">{group(p.price)}</td>
            <td class="is-num">{group(p.area_sqm)}</td>
            <td class="is-num">{p.rooms || "—"}</td>
            <td class="is-num">{group(per_sqm(p))}</td>
            <td class="whitespace-nowrap text-mid"><.source_link url={p.url} source={p.source} /></td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  @impl true
  def handle_event("city_property_type", %{"type" => type}, socket) do
    socket = assign(socket, :city_property_type, type)
    {:noreply, assign(socket, :city_medians, city_medians(socket))}
  end

  def handle_event("city_transaction_type", %{"type" => type}, socket) do
    socket = assign(socket, :city_transaction_type, type)
    {:noreply, assign(socket, :city_medians, city_medians(socket))}
  end

  def handle_event("refresh_stats", _params, socket) do
    {:noreply, load_stats(socket, &fresh/2)}
  end

  @impl true
  def handle_event("filter_property_type", %{"type" => type}, socket) do
    socket =
      socket
      |> assign(:selected_property_type, type)
      |> refresh_district_prices()

    {:noreply, socket}
  end

  @impl true
  def handle_event("filter_transaction_type", %{"type" => type}, socket) do
    # Reset sort to appropriate default when switching transaction type
    default_sort = if type == "all", do: "sale_count", else: "count"
    
    socket =
      socket
      |> assign(:selected_transaction_type, type)
      |> assign(:sort_by, default_sort)
      |> refresh_district_prices()

    {:noreply, socket}
  end

  @impl true
  def handle_event("filter_area", %{"min_area" => min_str, "max_area" => max_str}, socket) do
    min_area = parse_int_or_nil(min_str)
    max_area = parse_int_or_nil(max_str)
    
    socket =
      socket
      |> assign(:min_area, min_area)
      |> assign(:max_area, max_area)
      |> refresh_district_prices()

    {:noreply, socket}
  end

  @impl true
  def handle_event("set_area_preset", %{"preset" => preset}, socket) do
    {min_area, max_area} = case preset do
      "small" -> {20, 40}
      "medium" -> {40, 60}
      "large" -> {60, 100}
      "clear" -> {nil, nil}
      _ -> {nil, nil}
    end
    
    socket =
      socket
      |> assign(:min_area, min_area)
      |> assign(:max_area, max_area)
      |> refresh_district_prices()

    {:noreply, socket}
  end

  @impl true
  def handle_event("filter_rooms", %{"rooms" => rooms_str}, socket) do
    {min_rooms, max_rooms} = case rooms_str do
      "1" -> {1, 1}
      "2" -> {2, 2}
      "3" -> {3, 3}
      "4+" -> {4, nil}
      "clear" -> {nil, nil}
      _ -> {nil, nil}
    end
    
    socket =
      socket
      |> assign(:min_rooms, min_rooms)
      |> assign(:max_rooms, max_rooms)
      |> refresh_district_prices()

    {:noreply, socket}
  end

  @impl true
  def handle_event("toggle_district", %{"district" => district}, socket) do
    socket = if socket.assigns.expanded_district == district do
      # Collapse
      socket
      |> assign(:expanded_district, nil)
      |> assign(:district_properties, [])
    else
      # Expand with properties
      properties = fetch_district_properties(
        socket.assigns.region,
        district,
        socket.assigns.selected_property_type,
        socket.assigns.selected_transaction_type,
        socket.assigns.min_area,
        socket.assigns.max_area,
        socket.assigns.min_rooms,
        socket.assigns.max_rooms
      )
      
      socket
      |> assign(:expanded_district, district)
      |> assign(:district_properties, properties)
    end
    
    {:noreply, socket}
  end

  @impl true
  def handle_event("sort_prices", %{"column" => column}, socket) do
    # Toggle direction if same column, otherwise default to desc
    new_dir = if socket.assigns.sort_by == column do
      if socket.assigns.sort_dir == :desc, do: :asc, else: :desc
    else
      :desc
    end
    
    socket =
      socket
      |> assign(:sort_by, column)
      |> assign(:sort_dir, new_dir)
      |> sort_filtered_prices()

    {:noreply, socket}
  end

  defp parse_int_or_nil(""), do: nil
  defp parse_int_or_nil(nil), do: nil
  defp parse_int_or_nil(str) when is_binary(str) do
    case Integer.parse(str) do
      {n, _} -> n
      :error -> nil
    end
  end

  defp city_medians(%{assigns: a}) do
    cached({:medians, a.region, a.city_property_type, a.city_transaction_type}, fn ->
      calculate_city_medians(a.region, a.city_property_type, a.city_transaction_type)
    end)
  end

  defp refresh_district_prices(socket) do
    filtered = calculate_filtered_district_prices(
      socket.assigns.region,
      socket.assigns.selected_property_type,
      socket.assigns.selected_transaction_type,
      socket.assigns.min_area,
      socket.assigns.max_area,
      socket.assigns.min_rooms,
      socket.assigns.max_rooms
    )
    
    socket
    |> assign(:filtered_district_prices, filtered)
    |> assign(:expanded_district, nil)
    |> assign(:district_properties, [])
    |> sort_filtered_prices()
  end

  # Market analytics over ALL properties (including delisted ones) - the
  # historical archive is what makes trends and velocity computable
  defp calculate_city_medians(region, property_type, transaction_type) do
    {pmin, pmax} = price_range(transaction_type)

    Repo.all(
      from p in scoped(region),
        where:
          p.transaction_type == ^transaction_type and p.property_type == ^property_type and
            not is_nil(p.price) and p.price >= ^pmin and p.price <= ^pmax and
            not is_nil(p.area_sqm) and p.area_sqm > 0 and not is_nil(p.city),
        group_by: fragment("SPLIT_PART(?, ',', 1)", p.city),
        having: count(p.id) >= 10,
        order_by: [
          desc:
            fragment(
              "percentile_cont(0.5) WITHIN GROUP (ORDER BY ?::float / ?::float)",
              p.price,
              p.area_sqm
            )
        ],
        select: %{
          city: fragment("SPLIT_PART(?, ',', 1)", p.city),
          median_sqm:
            fragment(
              "percentile_cont(0.5) WITHIN GROUP (ORDER BY ?::float / ?::float)",
              p.price,
              p.area_sqm
            ),
          median_price: fragment("percentile_cont(0.5) WITHIN GROUP (ORDER BY ?::float)", p.price),
          count: count(p.id)
        }
    )
  end

  defp calculate_market_stats(region) do
    {sale_min, sale_max} = price_range("sprzedaż")
    {rent_min, rent_max} = price_range("wynajem")

    monthly_sale =
      Repo.all(
        from p in scoped(region),
          where:
            p.transaction_type == "sprzedaż" and p.property_type == "mieszkanie" and
              not is_nil(p.price) and p.price >= ^sale_min and p.price <= ^sale_max and
              not is_nil(p.area_sqm) and p.area_sqm > 0,
          group_by: fragment("to_char(?, 'YYYY-MM')", p.inserted_at),
          order_by: fragment("to_char(?, 'YYYY-MM')", p.inserted_at),
          select: %{
            month: fragment("to_char(?, 'YYYY-MM')", p.inserted_at),
            value:
              fragment(
                "percentile_cont(0.5) WITHIN GROUP (ORDER BY ?::float / ?::float)",
                p.price,
                p.area_sqm
              ),
            count: count(p.id)
          }
      )

    monthly_rent =
      Repo.all(
        from p in scoped(region),
          where:
            p.transaction_type == "wynajem" and p.property_type == "mieszkanie" and
              not is_nil(p.price) and p.price >= ^rent_min and p.price <= ^rent_max,
          group_by: fragment("to_char(?, 'YYYY-MM')", p.inserted_at),
          order_by: fragment("to_char(?, 'YYYY-MM')", p.inserted_at),
          select: %{
            month: fragment("to_char(?, 'YYYY-MM')", p.inserted_at),
            value: fragment("percentile_cont(0.5) WITHIN GROUP (ORDER BY ?::float)", p.price),
            count: count(p.id)
          }
      )

    monthly_volume =
      Repo.all(
        from p in scoped(region),
          group_by: [fragment("to_char(?, 'YYYY-MM')", p.inserted_at), p.source],
          order_by: fragment("to_char(?, 'YYYY-MM')", p.inserted_at),
          select: {fragment("to_char(?, 'YYYY-MM')", p.inserted_at), p.source, count(p.id)}
      )
      |> Enum.group_by(fn {month, _, _} -> month end)
      |> Enum.map(fn {month, rows} ->
        by_source = Map.new(rows, fn {_, source, count} -> {source, count} end)
        olx = Map.get(by_source, "olx", 0)
        otodom = Map.get(by_source, "otodom", 0)
        other = (by_source |> Map.values() |> Enum.sum()) - olx - otodom
        %{month: month, olx: olx, otodom: otodom, other: other}
      end)
      |> Enum.sort_by(& &1.month)

    velocity =
      Repo.all(
        from p in scoped(region),
          where:
            p.active == false and not is_nil(p.last_seen_at) and
              not is_nil(p.transaction_type) and p.last_seen_at > p.inserted_at,
          group_by: p.transaction_type,
          select: %{
            key: p.transaction_type,
            median_days:
              fragment(
                "percentile_cont(0.5) WITHIN GROUP (ORDER BY EXTRACT(EPOCH FROM (? - ?)) / 86400.0)",
                p.last_seen_at,
                p.inserted_at
              ),
            count: count(p.id)
          }
      )

    velocity_by_type =
      Repo.all(
        from p in scoped(region),
          where:
            p.active == false and not is_nil(p.last_seen_at) and
              not is_nil(p.property_type) and p.last_seen_at > p.inserted_at,
          group_by: p.property_type,
          having: count(p.id) >= 10,
          order_by: [
            asc:
              fragment(
                "percentile_cont(0.5) WITHIN GROUP (ORDER BY EXTRACT(EPOCH FROM (? - ?)) / 86400.0)",
                p.last_seen_at,
                p.inserted_at
              )
          ],
          select: %{
            key: p.property_type,
            median_days:
              fragment(
                "percentile_cont(0.5) WITHIN GROUP (ORDER BY EXTRACT(EPOCH FROM (? - ?)) / 86400.0)",
                p.last_seen_at,
                p.inserted_at
              ),
            count: count(p.id)
          }
      )

    %{
      monthly_sale: monthly_sale,
      monthly_rent: monthly_rent,
      monthly_volume: monthly_volume,
      velocity: Map.new(velocity, &{&1.key, &1}),
      velocity_by_type: velocity_by_type,
      tracked_since: Repo.one(from p in scoped(region), select: min(p.inserted_at)),
      delisted_count:
        Repo.aggregate(from(p in scoped(region), where: p.active == false), :count, :id)
    }
  end

  defp calculate_stats(region) do
    total_properties = Repo.aggregate(scoped(region), :count, :id)
    active_properties = Repo.aggregate(from(p in scoped(region), where: p.active == true), :count, :id)

    # Geocoding stats
    geocoded_count =
      Repo.aggregate(
        from(p in scoped(region),
          where: not is_nil(p.latitude) and not is_nil(p.longitude) and p.active == true
        ),
        :count,
        :id
      )

    geocoded_percentage = if active_properties > 0, do: geocoded_count / active_properties * 100, else: 0.0

    # AQI stats (check air_quality_cache)
    aqi_count =
      try do
        Repo.one(
          from p in scoped(region),
            join: aq in "air_quality_cache",
            on: fragment("ROUND(?::numeric, 2)", p.latitude) == aq.lat and
               fragment("ROUND(?::numeric, 2)", p.longitude) == aq.lng,
            where: p.active == true and not is_nil(p.latitude) and not is_nil(p.longitude),
            select: count(p.id, :distinct)
        ) || 0
      rescue
        _ -> 0
      end

    aqi_percentage = if geocoded_count > 0, do: aqi_count / geocoded_count * 100, else: 0.0

    # Added today
    today = DateTime.utc_now() |> DateTime.add(-24, :hour)
    added_today = Repo.aggregate(from(p in scoped(region), where: p.inserted_at >= ^today), :count, :id)

    # By source
    by_source =
      Repo.all(
        from p in scoped(region),
          where: p.active == true,
          group_by: p.source,
          select: {p.source, count(p.id)},
          order_by: [desc: count(p.id)]
      )

    # Top cities - normalize by extracting base city name (before comma)
    # This groups "Kraków", "Kraków, Stare Miasto", "Kraków, Podgórze" all as "Kraków"
    top_cities =
      Repo.all(
        from p in scoped(region),
          where: p.active == true and not is_nil(p.city),
          group_by: fragment("SPLIT_PART(?, ',', 1)", p.city),
          select: {fragment("SPLIT_PART(?, ',', 1)", p.city), count(p.id)},
          order_by: [desc: count(p.id)],
          limit: 10
      )

    # Data quality
    with_price = Repo.aggregate(from(p in scoped(region), where: p.active == true and not is_nil(p.price)), :count, :id)
    with_area = Repo.aggregate(from(p in scoped(region), where: p.active == true and not is_nil(p.area_sqm)), :count, :id)
    with_rooms = Repo.aggregate(from(p in scoped(region), where: p.active == true and not is_nil(p.rooms)), :count, :id)

    complete_data =
      Repo.aggregate(
        from(p in scoped(region),
          where:
            p.active == true and
            not is_nil(p.price) and
            not is_nil(p.area_sqm) and
            not is_nil(p.transaction_type) and
            not is_nil(p.property_type)
        ),
        :count,
        :id
      )

    # Recent activity (last 7 days)
    recent_activity =
      0..6
      |> Enum.map(fn days_ago ->
        date = Date.utc_today() |> Date.add(-days_ago)
        start_datetime = DateTime.new!(date, ~T[00:00:00], "Etc/UTC")
        end_datetime = DateTime.new!(date, ~T[23:59:59], "Etc/UTC")

        total =
          Repo.aggregate(
            from(p in scoped(region), where: p.inserted_at >= ^start_datetime and p.inserted_at <= ^end_datetime),
            :count,
            :id
          )

        olx =
          Repo.aggregate(
            from(p in scoped(region),
              where: p.source == "olx" and p.inserted_at >= ^start_datetime and p.inserted_at <= ^end_datetime
            ),
            :count,
            :id
          )

        otodom =
          Repo.aggregate(
            from(p in scoped(region),
              where: p.source == "otodom" and p.inserted_at >= ^start_datetime and p.inserted_at <= ^end_datetime
            ),
            :count,
            :id
          )

        %{
          date: Calendar.strftime(date, "%Y-%m-%d"),
          total: total,
          olx: olx,
          otodom: otodom
        }
      end)
      |> Enum.reverse()

    # Price drops
    price_drops =
      RealEstate.get_properties_with_price_drops(7)
      |> Enum.filter(fn {p, _} -> region in [nil, p.voivodeship] end)
      |> Enum.take(10)

    # Price statistics for sale properties
    sale_price_stats = calculate_price_stats(region, "sprzedaż")
    rent_price_stats = calculate_price_stats(region, "wynajem")

    
    # Room distribution
    room_distribution =
      Repo.all(
        from p in scoped(region),
          where: p.active == true and not is_nil(p.rooms),
          group_by: p.rooms,
          select: {p.rooms, count(p.id)},
          order_by: p.rooms
      )
      |> Enum.take(8)

    # Stale properties (not seen in 96+ hours / 4 days)
    cutoff = DateTime.utc_now() |> DateTime.add(-@stale_hours * 3600, :second)
    stale_count = Repo.aggregate(
      from(p in scoped(region), where: p.active == true and p.last_seen_at < ^cutoff),
      :count, :id
    )

    stale_by_source = from(p in scoped(region),
      where: p.active == true and p.last_seen_at < ^cutoff,
      group_by: p.source,
      select: {p.source, count(p.id)}
    )
    |> Repo.all()
    |> Enum.into(%{})

    # Missing data breakdown
    missing_price = Repo.aggregate(from(p in scoped(region), where: p.active == true and is_nil(p.price)), :count, :id)
    missing_area = Repo.aggregate(from(p in scoped(region), where: p.active == true and is_nil(p.area_sqm)), :count, :id)
    missing_rooms = Repo.aggregate(from(p in scoped(region), where: p.active == true and is_nil(p.rooms)), :count, :id)
    missing_location = Repo.aggregate(from(p in scoped(region), where: p.active == true and is_nil(p.latitude)), :count, :id)

    %{
      total_properties: total_properties,
      active_properties: active_properties,
      geocoded_count: geocoded_count,
      geocoded_percentage: geocoded_percentage,
      aqi_count: aqi_count,
      aqi_percentage: aqi_percentage,
      added_today: added_today,
      by_source: by_source,
      top_cities: top_cities,
      with_price: with_price,
      with_area: with_area,
      with_rooms: with_rooms,
      complete_data: complete_data,
      recent_activity: recent_activity,
      price_drops: price_drops,
      sale_price_stats: sale_price_stats,
      rent_price_stats: rent_price_stats,
      room_distribution: room_distribution,
      stale_count: stale_count,
      stale_by_source: stale_by_source,
      missing_price: missing_price,
      missing_area: missing_area,
      missing_rooms: missing_rooms,
      missing_location: missing_location
    }
  end

  defp calculate_price_stats(region, transaction_type) do
    {min_valid, max_valid} = price_range(transaction_type)
    
    query = from p in scoped(region),
      where: p.active == true and 
             p.transaction_type == ^transaction_type and 
             not is_nil(p.price) and 
             p.price >= ^min_valid and
             p.price <= ^max_valid and
             not is_nil(p.area_sqm) and
             p.area_sqm > 0

    count = Repo.aggregate(query, :count, :id)
    
    if count > 0 do
      avg_price = Repo.aggregate(query, :avg, :price)
      min_price = Repo.aggregate(query, :min, :price)
      max_price = Repo.aggregate(query, :max, :price)
      
      # Calculate average price per sqm
      avg_price_per_sqm = Repo.one(
        from p in scoped(region),
          where: p.active == true and 
                 p.transaction_type == ^transaction_type and 
                 not is_nil(p.price) and 
                 p.price >= ^min_valid and
                 p.price <= ^max_valid and
                 not is_nil(p.area_sqm) and
                 p.area_sqm > 0,
          select: avg(p.price / p.area_sqm)
      )

      %{
        count: count,
        avg_price: avg_price && Decimal.round(avg_price, 0),
        min_price: min_price,
        max_price: max_price,
        avg_price_per_sqm: avg_price_per_sqm && Decimal.round(avg_price_per_sqm, 0)
      }
    else
      %{count: 0, avg_price: nil, min_price: nil, max_price: nil, avg_price_per_sqm: nil}
    end
  end

  defp sort_filtered_prices(socket) do
    prices = socket.assigns.filtered_district_prices
    sort_by = socket.assigns.sort_by
    sort_dir = socket.assigns.sort_dir
    mode = socket.assigns.selected_transaction_type
    
    sorted = Enum.sort_by(prices, fn item ->
      case {mode, sort_by} do
        # All mode (both sale and rent)
        {"all", "district"} -> item.district
        {"all", "sale_count"} -> item.sale.count
        {"all", "sale_avg"} -> decimal_to_float(item.sale.avg_price)
        {"all", "sale_min"} -> decimal_to_float(item.sale.min_price)
        {"all", "sale_max"} -> decimal_to_float(item.sale.max_price)
        {"all", "sale_sqm"} -> decimal_to_float(item.sale.avg_per_sqm)
        {"all", "rent_count"} -> item.rent.count
        {"all", "rent_avg"} -> decimal_to_float(item.rent.avg_price)
        {"all", "rent_min"} -> decimal_to_float(item.rent.min_price)
        {"all", "rent_max"} -> decimal_to_float(item.rent.max_price)
        {"all", "rent_sqm"} -> decimal_to_float(item.rent.avg_per_sqm)
        
        # Single mode (sprzedaż or wynajem only)
        {_, "district"} -> item.district
        {_, "count"} -> item.stats.count
        {_, "avg"} -> decimal_to_float(item.stats.avg_price)
        {_, "min"} -> decimal_to_float(item.stats.min_price)
        {_, "max"} -> decimal_to_float(item.stats.max_price)
        {_, "sqm"} -> decimal_to_float(item.stats.avg_per_sqm)
        
        _ -> 0
      end
    end, if(sort_dir == :desc, do: :desc, else: :asc))
    
    assign(socket, :filtered_district_prices, sorted)
  end

  defp decimal_to_float(nil), do: 0.0
  defp decimal_to_float(decimal), do: Decimal.to_float(decimal)

  # Every stats query starts here, so one region picker scopes the whole page
  defp scoped(nil), do: Property
  defp scoped(region), do: where(Property, [p], p.voivodeship == ^region)

  # Side-by-side regional numbers for the "all regions" view: flats only for the
  # price medians, same outlier bounds as price_range/1
  defp calculate_region_stats do
    since = DateTime.utc_now() |> DateTime.add(-24, :hour)

    rows =
      Repo.all(
        from p in Property,
          where: not is_nil(p.voivodeship),
          group_by: p.voivodeship,
          select: {p.voivodeship, %{
            total: count(p.id),
            active: filter(count(p.id), p.active == true),
            added_24h: filter(count(p.id), p.inserted_at >= ^since),
            sale_sqm:
              fragment(
                "percentile_cont(0.5) WITHIN GROUP (ORDER BY ?::float / ?::float) FILTER (WHERE ? = 'sprzedaż' AND ? = 'mieszkanie' AND ? BETWEEN 30000 AND 50000000 AND ? > 0)",
                p.price, p.area_sqm, p.transaction_type, p.property_type, p.price, p.area_sqm
              ),
            rent:
              fragment(
                "percentile_cont(0.5) WITHIN GROUP (ORDER BY ?::float) FILTER (WHERE ? = 'wynajem' AND ? = 'mieszkanie' AND ? BETWEEN 300 AND 100000)",
                p.price, p.transaction_type, p.property_type, p.price
              ),
            days_on_market:
              fragment(
                "percentile_cont(0.5) WITHIN GROUP (ORDER BY EXTRACT(EPOCH FROM (? - ?)) / 86400.0) FILTER (WHERE NOT ? AND ? > ?)",
                p.last_seen_at, p.inserted_at, p.active, p.last_seen_at, p.inserted_at
              )
          }}
      )
      |> Map.new()

    empty = %{total: 0, active: 0, added_24h: 0, sale_sqm: nil, rent: nil, days_on_market: nil}
    Enum.map(Voivodeships.all(), &Map.merge(Map.get(rows, &1.name, empty), %{slug: &1.slug, label: &1.label}))
  end

  defp get_property_types do
    Repo.all(
      from p in Property,
        where: not is_nil(p.property_type),
        group_by: p.property_type,
        select: {p.property_type, count(p.id)},
        order_by: [desc: count(p.id)]
    )
  end

  # Price sanity filters to exclude misclassified listings
  # Sale: 30k - 50M zł (anything below 30k is likely rent misclassified as sale)
  # Rent: 300 - 100k zł/month
  defp price_range("sprzedaż"), do: {Decimal.new("30000"), Decimal.new("50000000")}
  defp price_range("wynajem"), do: {Decimal.new("300"), Decimal.new("100000")}
  defp price_range(_), do: {Decimal.new("1"), Decimal.new("999999999")}

  defp calculate_filtered_district_prices(region, property_type, transaction_type, min_area, max_area, min_rooms, max_rooms) do
    filters = %{min_area: min_area, max_area: max_area, min_rooms: min_rooms, max_rooms: max_rooms}
    
    # Get districts with this property type (with price sanity filter)
    # Uses the FULL archive including delisted listings
    base_query = from p in scoped(region),
      where: p.property_type == ^property_type and
             not is_nil(p.district) and 
             p.district != "" and
             not is_nil(p.price)
    
    # Add area filters
    base_query = if min_area do
      where(base_query, [p], not is_nil(p.area_sqm) and p.area_sqm >= ^min_area)
    else
      base_query
    end
    
    base_query = if max_area do
      where(base_query, [p], not is_nil(p.area_sqm) and p.area_sqm <= ^max_area)
    else
      base_query
    end
    
    # Add room filters
    base_query = if min_rooms do
      where(base_query, [p], not is_nil(p.rooms) and p.rooms >= ^min_rooms)
    else
      base_query
    end
    
    base_query = if max_rooms do
      where(base_query, [p], p.rooms <= ^max_rooms)
    else
      base_query
    end
    
    # Add transaction type and price range filter if not "all"
    base_query = case transaction_type do
      "all" -> 
        # For "all" mode, we accept prices valid for either sale OR rent
        # This means: >= 300 (rent min) and <= 50M (sale max)
        where(base_query, [p], p.price >= ^Decimal.new("300") and p.price <= ^Decimal.new("50000000"))
      type -> 
        {min_price, max_price} = price_range(type)
        base_query
        |> where([p], p.transaction_type == ^type)
        |> where([p], p.price >= ^min_price and p.price <= ^max_price)
    end

    districts = Repo.all(
      from p in subquery(base_query),
        group_by: p.district,
        select: p.district,
        order_by: [desc: count(p.id)],
        limit: 25
    )

    Enum.map(districts, fn district ->
      case transaction_type do
        "all" ->
          # Show both sale and rent
          sale = get_district_stats(region, property_type, district, "sprzedaż", filters)
          rent = get_district_stats(region, property_type, district, "wynajem", filters)
          %{district: district, sale: sale, rent: rent, mode: :both}
        
        type ->
          # Show only selected type
          stats = get_district_stats(region, property_type, district, type, filters)
          %{district: district, stats: stats, mode: :single, transaction_type: type}
      end
    end)
    |> Enum.filter(fn item ->
      case item.mode do
        :both -> item.sale.count > 0 or item.rent.count > 0
        :single -> item.stats.count > 0
      end
    end)
  end

  defp get_district_stats(region, property_type, district, transaction_type, filters) do
    {min_valid, max_valid} = price_range(transaction_type)
    base_query = from(p in scoped(region),
      where: p.property_type == ^property_type and
             p.district == ^district and
             p.transaction_type == ^transaction_type and
             not is_nil(p.price) and
             p.price >= ^min_valid and
             p.price <= ^max_valid)
    
    # Apply area filters
    base_query = if filters[:min_area] do
      where(base_query, [p], not is_nil(p.area_sqm) and p.area_sqm >= ^filters[:min_area])
    else
      base_query
    end
    
    base_query = if filters[:max_area] do
      where(base_query, [p], not is_nil(p.area_sqm) and p.area_sqm <= ^filters[:max_area])
    else
      base_query
    end
    
    # Apply room filters
    base_query = if filters[:min_rooms] do
      where(base_query, [p], not is_nil(p.rooms) and p.rooms >= ^filters[:min_rooms])
    else
      base_query
    end
    
    base_query = if filters[:max_rooms] do
      where(base_query, [p], p.rooms <= ^filters[:max_rooms])
    else
      base_query
    end
    
    count = Repo.aggregate(base_query, :count, :id)
    avg_price = Repo.aggregate(base_query, :avg, :price)
    min_price = Repo.aggregate(base_query, :min, :price)
    max_price = Repo.aggregate(base_query, :max, :price)

    # For avg_per_sqm, also apply the same filters
    sqm_query = from(p in scoped(region),
      where: p.property_type == ^property_type and
             p.district == ^district and
             p.transaction_type == ^transaction_type and
             not is_nil(p.price) and 
             p.price >= ^min_valid and
             p.price <= ^max_valid and
             not is_nil(p.area_sqm) and
             p.area_sqm > 0)
    
    sqm_query = if filters[:min_area] do
      where(sqm_query, [p], p.area_sqm >= ^filters[:min_area])
    else
      sqm_query
    end
    
    sqm_query = if filters[:max_area] do
      where(sqm_query, [p], p.area_sqm <= ^filters[:max_area])
    else
      sqm_query
    end
    
    sqm_query = if filters[:min_rooms] do
      where(sqm_query, [p], not is_nil(p.rooms) and p.rooms >= ^filters[:min_rooms])
    else
      sqm_query
    end
    
    sqm_query = if filters[:max_rooms] do
      where(sqm_query, [p], p.rooms <= ^filters[:max_rooms])
    else
      sqm_query
    end

    avg_per_sqm = Repo.one(from p in subquery(sqm_query), select: avg(p.price / p.area_sqm))

    %{
      count: count || 0,
      avg_price: avg_price && Decimal.round(avg_price, 0),
      avg_per_sqm: avg_per_sqm && Decimal.round(avg_per_sqm, 0),
      min_price: min_price,
      max_price: max_price
    }
  end

  defp fetch_district_properties(region, district, property_type, transaction_type, min_area, max_area, min_rooms, max_rooms) do
    # Build base query
    base_query = from p in scoped(region),
      where: p.property_type == ^property_type and
             p.district == ^district and
             not is_nil(p.price),
      order_by: [desc: p.active, desc: p.inserted_at],
      limit: 20,
      select: %{
        id: p.id,
        active: p.active,
        title: p.title,
        price: p.price,
        area_sqm: p.area_sqm,
        rooms: p.rooms,
        transaction_type: p.transaction_type,
        source: p.source,
        url: p.url
      }

    # Add transaction type filter and price range
    base_query = case transaction_type do
      "all" -> 
        where(base_query, [p], p.price >= ^Decimal.new("300") and p.price <= ^Decimal.new("50000000"))
      type -> 
        {min_price, max_price} = price_range(type)
        base_query
        |> where([p], p.transaction_type == ^type)
        |> where([p], p.price >= ^min_price and p.price <= ^max_price)
    end

    # Add area filters
    base_query = if min_area do
      where(base_query, [p], not is_nil(p.area_sqm) and p.area_sqm >= ^min_area)
    else
      base_query
    end
    
    base_query = if max_area do
      where(base_query, [p], not is_nil(p.area_sqm) and p.area_sqm <= ^max_area)
    else
      base_query
    end

    # Add room filters
    base_query = if min_rooms do
      where(base_query, [p], not is_nil(p.rooms) and p.rooms >= ^min_rooms)
    else
      base_query
    end
    
    base_query = if max_rooms do
      where(base_query, [p], p.rooms <= ^max_rooms)
    else
      base_query
    end

    Repo.all(base_query)
  end
end
