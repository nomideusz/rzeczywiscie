defmodule RzeczywiscieWeb.DealsLive do
  @moduledoc """
  What is worth a look, in three views:

    * scored - DealScorer points for Kraków listings
    * ai     - listings read by the LLM, with its score and findings
    * drops  - price cuts from the last 7 days

  Every filter lives in one map, keyed by the form field names.
  """
  use RzeczywiscieWeb, :live_view
  import Ecto.Query
  import RzeczywiscieWeb.Layouts, only: [app: 1]
  import RzeczywiscieWeb.ListingComponents

  alias Rzeczywiscie.Cache
  alias Rzeczywiscie.RealEstate.{DealScorer, Property}
  alias Rzeczywiscie.Repo

  @views [{"scored", "Scored"}, {"ai", "AI analysis"}, {"drops", "Price drops"}]
  @per_page 20

  # Deals only change when scrapers run: cache per filter combo so visits and
  # filter changes don't rescore the whole market. Refresh bypasses it.
  @cache_ttl_ms 300_000

  @defaults %{
    "offer" => "", "type" => "", "min_points" => "15",
    "search" => "", "city" => "", "district" => "", "source" => "",
    "score" => "", "seller" => "", "condition" => "", "urgency" => "",
    "red_flags" => "", "good_signs" => "",
    "price_min" => "", "price_max" => "", "area_min" => "", "area_max" => "",
    "sort" => "score"
  }

  # The filters each view understands; the rest stay set but don't apply there
  @view_keys %{
    "scored" => ~w(offer type min_points),
    "ai" => Map.keys(@defaults) -- ~w(min_points sort),
    "drops" => []
  }

  @points [{"10", "10 and up"}, {"15", "15 and up"}, {"20", "20 and up"}, {"25", "25 and up"}, {"30", "30 and up"}]
  @offers [{"", "Both"}, {"sprzedaż", "Sale"}, {"wynajem", "Rent"}]
  @sources [{"", "Both"}, {"olx", "OLX"}, {"otodom", "Otodom"}]
  @scores [{"", "Any"}, {"8", "8 to 10"}, {"5", "5 to 7"}, {"0", "Under 5"}]
  @sellers [{"", "Any"}, {"very_motivated", "Very motivated"}, {"motivated", "Motivated"}]
  @conditions [
    {"", "Any"}, {"new", "New"}, {"renovated", "Renovated"}, {"good", "Good"},
    {"to_finish", "To finish"}, {"needs_renovation", "Needs renovation"}
  ]
  @urgencies [{"", "Any"}, {"7", "7 and up"}, {"5", "5 and up"}]
  @sorts [
    {"score", "Best score"}, {"urgency", "Most urgent"}, {"newest", "Newest analysis"},
    {"price_asc", "Lowest price"}, {"price_desc", "Highest price"},
    {"sqm_asc", "Lowest zł/m²"}, {"sqm_desc", "Highest zł/m²"}
  ]

  # How many the scored and price drop views list at most
  @scored_limit 30
  @drops_limit 15

  # Only homes are scored
  @scored_types [{"", "Both"}, {"mieszkanie", "Apartment"}, {"dom", "House"}]

  # Fields with fixed choices accept nothing else. The scored ones are also cache
  # keys, and cached entries are never dropped.
  @choices %{
    "offer" => @offers, "min_points" => @points, "source" => @sources, "score" => @scores,
    "seller" => @sellers, "condition" => @conditions, "urgency" => @urgencies, "sort" => @sorts
  }

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Deals, Kruk")
     |> assign(:views, @views)
     |> assign(:filters, @defaults)
     |> assign(:page, 1)
     |> assign(:loading, true)
     |> assign(:deals, [])
     |> assign(:drops, [])
     |> assign(:listings, [])
     |> assign(:total, 0)
     |> assign(:total_pages, 1)
     |> assign(:updated_at, nil)
     |> assign(:summary, nil)
     |> assign(:ai_stats, nil)
     |> assign(:choices, nil)}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    view = if List.keymember?(@views, params["view"], 0), do: params["view"], else: "scored"
    {:noreply, socket |> assign(:view, view) |> merge_filters(%{})}
  end

  @impl true
  def handle_event("filter", params, socket) do
    changes =
      for {key, value} <- params, is_map_key(@defaults, key), allowed?(key, value), into: %{}, do: {key, value}

    {:noreply, merge_filters(socket, changes)}
  end

  def handle_event("remove", %{"keys" => keys}, socket) do
    cleared = Map.take(@defaults, String.split(keys, ","))
    {:noreply, merge_filters(socket, cleared)}
  end

  def handle_event("clear", _params, socket) do
    {:noreply, merge_filters(socket, @defaults)}
  end

  def handle_event("page", %{"to" => to}, socket) do
    page = to |> String.to_integer() |> max(1) |> min(socket.assigns.total_pages)
    {:noreply, socket |> assign(:page, page) |> reload()}
  end

  def handle_event("refresh", _params, socket), do: {:noreply, reload(socket, 0)}

  @impl true
  def handle_info({:load, ttl}, socket), do: {:noreply, socket |> load(ttl) |> assign(:loading, false)}

  defp allowed?(key, value) when is_binary(value),
    do: not is_map_key(@choices, key) or List.keymember?(@choices[key], value, 0)

  defp allowed?(_key, _value), do: false

  defp merge_filters(%{assigns: a} = socket, changes) do
    filters = Map.merge(a.filters, changes)

    # A type picked in the AI view may not exist among the scored ones
    filters =
      if a.view == "scored" and not List.keymember?(@scored_types, filters["type"], 0),
        do: %{filters | "type" => ""},
        else: filters

    socket |> assign(:filters, filters) |> assign(:page, 1) |> reload()
  end

  # Loads after the page is on screen; the first render shows the waiting state
  defp reload(socket, ttl \\ @cache_ttl_ms) do
    if connected?(socket), do: send(self(), {:load, ttl})
    assign(socket, :loading, true)
  end

  # ---- Data ----------------------------------------------------------------

  defp load(%{assigns: %{view: "scored", filters: f}} = socket, ttl) do
    opts = [
      limit: @scored_limit,
      transaction_type: blank_to_nil(f["offer"]),
      property_type: blank_to_nil(f["type"]),
      min_score: to_int(f["min_points"]) || 15
    ]

    deals = Cache.fetch({:hot_deals, opts}, ttl, fn -> DealScorer.get_hot_deals(opts) end)
    summary = Cache.fetch(:deals_summary, ttl, fn -> DealScorer.get_hot_deals_summary() end)

    assign(socket, deals: deals, summary: summary, total: length(deals), updated_at: DateTime.utc_now())
  end

  defp load(%{assigns: %{view: "drops"}} = socket, ttl) do
    drops = Cache.fetch(:price_drops, ttl, fn -> DealScorer.get_price_drops(7, @drops_limit) end)
    assign(socket, drops: drops, total: length(drops), updated_at: DateTime.utc_now())
  end

  defp load(%{assigns: %{view: "ai", filters: f}} = socket, ttl) do
    query = ai_query(f)
    total = Repo.aggregate(query, :count, :id)
    total_pages = max(1, ceil(total / @per_page))
    page = min(socket.assigns.page, total_pages)

    listings =
      query
      |> ai_sort(f["sort"])
      |> limit(@per_page)
      |> offset(^((page - 1) * @per_page))
      |> Repo.all()

    assign(socket,
      listings: listings,
      total: total,
      total_pages: total_pages,
      page: page,
      updated_at: DateTime.utc_now(),
      ai_stats: Cache.fetch(:ai_deal_stats, ttl, &ai_stats/0),
      choices: Cache.fetch(:ai_deal_choices, ttl, &ai_choices/0)
    )
  end

  defp analyzed, do: from(p in Property, where: p.active == true and not is_nil(p.llm_analyzed_at))

  defp ai_query(filters) do
    Enum.reduce(filters, analyzed(), fn
      {_key, ""}, q -> q
      {"offer", v}, q -> where(q, [p], p.transaction_type == ^v)
      {"type", v}, q -> where(q, [p], p.property_type == ^v)
      {"source", v}, q -> where(q, [p], p.source == ^v)
      {"city", v}, q -> where(q, [p], p.city == ^v)
      {"district", v}, q -> where(q, [p], p.district == ^v)
      {"seller", v}, q -> where(q, [p], p.llm_motivation == ^v)
      {"condition", v}, q -> where(q, [p], p.llm_condition == ^v)
      {"score", "8"}, q -> where(q, [p], p.llm_investment_score >= 8)
      {"score", "5"}, q -> where(q, [p], p.llm_investment_score >= 5 and p.llm_investment_score < 8)
      {"score", "0"}, q -> where(q, [p], p.llm_investment_score < 5 or is_nil(p.llm_investment_score))
      {"urgency", v}, q -> at_least(q, :llm_urgency, v)
      {"price_min", v}, q -> at_least(q, :price, v)
      {"price_max", v}, q -> at_most(q, :price, v)
      {"area_min", v}, q -> at_least(q, :area_sqm, v)
      {"area_max", v}, q -> at_most(q, :area_sqm, v)
      {"red_flags", "true"}, q -> where(q, [p], fragment("array_length(?, 1) > 0", p.llm_red_flags))
      {"good_signs", "true"}, q -> where(q, [p], fragment("array_length(?, 1) > 0", p.llm_positive_signals))
      {"search", v}, q -> where(q, [p], ilike(p.title, ^"%#{v}%") or ilike(p.llm_summary, ^"%#{v}%"))
      _other, q -> q
    end)
  end

  defp at_least(query, field, value) do
    if n = to_int(value), do: where(query, [p], field(p, ^field) >= ^n), else: query
  end

  defp at_most(query, field, value) do
    if n = to_int(value), do: where(query, [p], field(p, ^field) <= ^n), else: query
  end

  defp ai_sort(query, "urgency"), do: order_by(query, [p], desc_nulls_last: p.llm_urgency, desc: p.llm_analyzed_at)
  defp ai_sort(query, "newest"), do: order_by(query, [p], desc: p.llm_analyzed_at)
  defp ai_sort(query, "price_asc"), do: order_by(query, [p], asc_nulls_last: p.price)
  defp ai_sort(query, "price_desc"), do: order_by(query, [p], desc_nulls_last: p.price)

  defp ai_sort(query, "sqm_asc"),
    do: order_by(query, [p], asc_nulls_last: fragment("? / NULLIF(?, 0)", p.price, p.area_sqm))

  defp ai_sort(query, "sqm_desc"),
    do: order_by(query, [p], desc_nulls_last: fragment("? / NULLIF(?, 0)", p.price, p.area_sqm))

  defp ai_sort(query, _score),
    do: order_by(query, [p], desc_nulls_last: p.llm_investment_score, desc: p.llm_analyzed_at)

  defp ai_stats do
    Repo.one(
      from(p in analyzed(),
        select: %{
          total: count(p.id),
          high: filter(count(p.id), p.llm_investment_score >= 8),
          motivated: filter(count(p.id), p.llm_motivation in ["motivated", "very_motivated"]),
          renovation: filter(count(p.id), p.llm_condition == "needs_renovation"),
          average: avg(p.llm_investment_score)
        }
      )
    )
  end

  defp ai_choices do
    Map.new([:district, :city, :property_type], fn key ->
      {key,
       Repo.all(
         from(p in analyzed(),
           where: not is_nil(field(p, ^key)) and field(p, ^key) != "",
           select: field(p, ^key),
           distinct: true,
           order_by: field(p, ^key)
         )
       )}
    end)
  end

  defp blank_to_nil(""), do: nil
  defp blank_to_nil(value), do: value

  defp to_int(value) do
    case Integer.parse(value || "") do
      {n, _} -> n
      :error -> nil
    end
  end

  # ---- Page ----------------------------------------------------------------

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :chips, chips(assigns.view, assigns.filters))

    ~H"""
    <.app flash={@flash} current_path={@current_path}>
      <h1 class="sr-only">Deals</h1>

      <section class={["k-bar is-stacked", @view == "drops" && "is-plain"]} aria-label="Filters and view">
        <p class="k-count" aria-live="polite">
          <%= if @loading and @updated_at == nil do %>
            Loading
          <% else %>
            {if capped?(@view, @total) and @view == "scored", do: "Top "}<b>{group(@total)}</b> {count_words(@view, @total)}
          <% end %>
        </p>

        <div class="k-tools">
          <button :if={@view != "drops"} id="deal-filter-button" type="button" class="k-filter" popovertarget="deal-filters">
            Filters<i :if={@chips != []}>{length(@chips)}</i>
            <.icon name="hero-chevron-down-mini" class="k-chev size-5" />
          </button>
          <div class="k-chips">
            <button
              :for={{{_keys, label} = chip, i} <- Enum.with_index(@chips)}
              id={chip_id(chip)}
              type="button"
              phx-click={remove_chip(@chips, i)}
              aria-label={"Remove filter: #{label}"}
            >
              {label}<.icon name="hero-x-mark-mini" class="size-4" />
            </button>
          </div>
        </div>

        <nav class="k-switch" aria-label="Kind of deal">
          <.link :for={{key, label} <- @views} patch={~p"/deals?view=#{key}"} aria-current={@view == key && "true"}>
            {label}
          </.link>
        </nav>

        <div
          :if={@view != "drops"}
          id="deal-filters"
          class="k-panel"
          popover="auto"
          role="dialog"
          aria-label="Filters"
        >
          <form id={"deal-filter-form-#{@view}"} phx-change="filter" phx-submit="filter">
            <.scored_fields :if={@view == "scored"} f={@filters} />
            <.ai_fields :if={@view == "ai"} f={@filters} choices={@choices} />
          </form>
          <div class="k-done">
            <button type="button" class="k-go" popovertarget="deal-filters" popovertargetaction="hide">
              {show_words(@view, @total)}
            </button>
            <button type="button" class="k-clear" phx-click="clear">Clear all</button>
          </div>
        </div>
      </section>

      <div class={["k-page", @loading && "k-busy"]} aria-busy={to_string(@loading)}>
        <p :if={@total == 0} class="k-empty">
          <%= cond do %>
            <% @loading -> %>
              Comparing listings…
            <% @view == "drops" -> %>
              No price drops in the last 7 days. Prices are checked every 2 hours.
            <% @chips != [] -> %>
              No deals match these filters.
              <button type="button" class="k-link" phx-click={JS.push("clear") |> JS.focus(to: "#deal-filter-button")}>
                Clear all filters
              </button>
            <% true -> %>
              {if @view == "ai",
                do: "No listing has been analysed yet. The analysis runs every 6 hours.",
                else: "No listing scores high enough right now."}
          <% end %>
        </p>

        <ul :if={@total > 0} class="k-list">
          <%= case @view do %>
            <% "scored" -> %>
              <.scored_item :for={{property, score} <- @deals} property={property} score={score} />
            <% "ai" -> %>
              <.ai_item :for={property <- @listings} property={property} />
            <% "drops" -> %>
              <.drop_item :for={{property, history} <- @drops} property={property} history={history} />
          <% end %>
        </ul>

        <nav :if={@view == "ai" and @total_pages > 1} class="k-pages" aria-label="Pages">
          <button type="button" class="k-btn" phx-click="page" phx-value-to={@page - 1} disabled={@page == 1}>
            Previous
          </button>
          <p>Page {@page} of {@total_pages}</p>
          <button type="button" class="k-btn" phx-click="page" phx-value-to={@page + 1} disabled={@page == @total_pages}>
            Next
          </button>
        </nav>
      </div>

      <.about view={@view} summary={@summary} stats={@ai_stats} updated_at={@updated_at} loading={@loading} />
    </.app>
    """
  end

  defp count_words("scored", n), do: if(n == 1, do: "deal in Kraków", else: "deals in Kraków")
  defp count_words("ai", n), do: if(n == 1, do: "listing read by AI", else: "listings read by AI")
  defp count_words("drops", 1), do: "price drop in Kraków"
  defp count_words("drops", n) when n >= @drops_limit, do: "largest price drops in Kraków"
  defp count_words("drops", _), do: "price drops in Kraków"

  defp show_words(_view, 0), do: "No deals match"
  defp show_words(_view, 1), do: "Show 1 deal"
  defp show_words(view, n), do: "Show #{if capped?(view, n), do: "top "}#{group(n)} deals"

  # The list is full, so the number is a limit and not a total
  defp capped?("scored", n), do: n >= @scored_limit
  defp capped?("drops", n), do: n >= @drops_limit
  defp capped?(_view, _n), do: false

  defp chip_id({keys, _label}), do: "chip-" <> String.replace(hd(keys), "_", "-")

  # The pressed chip goes away, so the keyboard moves to its neighbour first
  defp remove_chip(chips, i) do
    {keys, _label} = Enum.at(chips, i)
    next = Enum.at(chips, i + 1) || (i > 0 && Enum.at(chips, i - 1))

    JS.push("remove", value: %{keys: Enum.join(keys, ",")})
    |> JS.focus(to: "#" <> if(next, do: chip_id(next), else: "deal-filter-button"))
  end

  # ---- Filter panel --------------------------------------------------------

  attr :f, :map, required: true

  defp scored_fields(assigns) do
    assigns = assign(assigns, offers: @offers, points: @points, types: @scored_types)

    ~H"""
    <div class="k-fields !grid-cols-[repeat(3,max-content)] min-[861px]:pl-(--side)">
      <.option_list legend="Offer" name="offer" value={@f["offer"]} options={@offers} />
      <.option_list legend="Type" name="type" value={@f["type"]} options={@types} />
      <.option_list legend="Points" name="min_points" value={@f["min_points"]} options={@points} />
    </div>
    """
  end

  attr :f, :map, required: true
  attr :choices, :map, default: nil

  defp ai_fields(assigns) do
    assigns =
      assign(assigns,
        offers: @offers, sources: @sources, scores: @scores, sellers: @sellers,
        conditions: @conditions, urgencies: @urgencies, sorts: @sorts,
        cities: named(assigns.choices, :city, "All cities"),
        districts: named(assigns.choices, :district, "All districts"),
        types: named(assigns.choices, :property_type, "All", &type_name/1)
      )

    ~H"""
    <div class="k-fields">
      <div class="k-two is-wide">
        <.panel_input label="Words in the title or summary" name="search" value={@f["search"]} placeholder="balkon, garaż" />
        <.panel_select label="City" name="city" value={@f["city"]} options={@cities} />
        <.panel_select label="District" name="district" value={@f["district"]} options={@districts} />
        <.panel_select label="Sort by" name="sort" value={@f["sort"]} options={@sorts} />
      </div>
      <div class="k-two">
        <.option_list legend="AI score" name="score" value={@f["score"]} options={@scores} />
        <.option_list legend="Seller" name="seller" value={@f["seller"]} options={@sellers} />
      </div>
      <div class="k-two">
        <.option_list legend="Condition" name="condition" value={@f["condition"]} options={@conditions} />
        <.option_list legend="Urgency" name="urgency" value={@f["urgency"]} options={@urgencies} />
      </div>
      <.option_list legend="Type" name="type" value={@f["type"]} options={@types} />
      <div class="k-two">
        <.option_list legend="Offer" name="offer" value={@f["offer"]} options={@offers} />
        <.option_list legend="Source" name="source" value={@f["source"]} options={@sources} />
      </div>
      <div class="k-two is-wide">
        <div role="group" aria-label="Price, zł">
          <span class="k-legend">Price, zł</span>
          <div class="k-range">
            <.panel_input label="From" name="price_min" value={@f["price_min"]} type="number" />
            <.panel_input label="To" name="price_max" value={@f["price_max"]} type="number" />
          </div>
        </div>
        <div role="group" aria-label="Area, m²">
          <span class="k-legend">Area, m²</span>
          <div class="k-range">
            <.panel_input label="From" name="area_min" value={@f["area_min"]} type="number" />
            <.panel_input label="To" name="area_max" value={@f["area_max"]} type="number" />
          </div>
        </div>
        <.option_list legend="Signals" name="good_signs" value={@f["good_signs"]} options={[{"", "Any"}, {"true", "Has good signs"}]} />
        <.option_list legend="Warnings" name="red_flags" value={@f["red_flags"]} options={[{"", "Any"}, {"true", "Has red flags"}]} />
      </div>
    </div>
    """
  end

  defp named(choices, key, any, label \\ & &1),
    do: [{"", any} | Enum.map((choices || %{})[key] || [], &{&1, label.(&1)})]

  # One chip per active filter: {keys it clears, text}
  defp chips(view, f) do
    allowed = @view_keys[view]

    [
      {["offer"], label(@offers, f["offer"])},
      {["type"], f["type"] != "" && type_name(f["type"])},
      {["min_points"], f["min_points"] != @defaults["min_points"] && "#{f["min_points"]} points and up"},
      {["score"], f["score"] != "" && "Score #{String.downcase(label(@scores, f["score"]))}"},
      {["seller"], f["seller"] != "" && "#{label(@sellers, f["seller"])} seller"},
      {["condition"], label(@conditions, f["condition"])},
      {["urgency"], f["urgency"] != "" && "Urgency #{f["urgency"]} and up"},
      {["city"], f["city"]},
      {["district"], f["district"]},
      {["price_min", "price_max"], range(f["price_min"], f["price_max"], "zł")},
      {["area_min", "area_max"], range(f["area_min"], f["area_max"], "m²")},
      {["source"], label(@sources, f["source"])},
      {["good_signs"], f["good_signs"] == "true" && "Good signs"},
      {["red_flags"], f["red_flags"] == "true" && "Red flags"},
      {["search"], f["search"] != "" && "“#{f["search"]}”"}
    ]
    |> Enum.filter(fn {keys, text} -> text not in [nil, false, ""] and hd(keys) in allowed end)
  end

  defp label(_options, ""), do: nil
  defp label(options, value), do: with({_, text} <- List.keyfind(options, value, 0, {nil, value}), do: text)

  defp range(min, max, unit) do
    case {to_int(min), to_int(max)} do
      {nil, nil} -> nil
      {a, nil} -> "From #{group(a)} #{unit}"
      {nil, b} -> "To #{group(b)} #{unit}"
      {a, b} -> "#{group(a)}–#{group(b)} #{unit}"
    end
  end

  # ---- Rows ----------------------------------------------------------------

  attr :property, :map, required: true
  attr :score, :map, required: true

  defp scored_item(assigns) do
    ~H"""
    <li class="k-item">
      <p class="k-lead">
        <span class="k-big" style={"--w: #{scale((@score.total_score - 10) / 50)}"}>{@score.total_score}</span>
        <small>points of 120</small>
      </p>
      <div class="k-body min-w-0">
        <.title property={@property} />
        <p class="k-why"><.reasons scores={@score.scores} /></p>
        <p :if={@score.market_context && @score.market_context.avg_price} class="text-mid">
          Average in {@property.district || "the area"}: {zloty(@score.market_context.avg_price)}<span :if={
            @score.market_context.avg_price_per_sqm
          }>, {zloty(@score.market_context.avg_price_per_sqm)}/m²</span><span :if={@score[:district_info]}>. District grade {@score.district_info.grade}</span>
        </p>
        <.description text={@property.description} />
      </div>
      <.photo src={@property.image_url} />
      <.facts property={@property} at={@property.inserted_at} />
    </li>
    """
  end

  attr :property, :map, required: true

  defp ai_item(assigns) do
    ~H"""
    <li class="k-item">
      <p class="k-lead">
        <span class="k-big" style={"--w: #{scale((@property.llm_investment_score || 0) / 10)}"}>
          {@property.llm_investment_score || "—"}
        </span>
        <small>of 10</small>
      </p>
      <div class="k-body min-w-0">
        <.title property={@property} />
        <p class="k-why">
          <b :if={verdict(@property) != ""}>{verdict(@property)}.</b>
          <span :if={@property.llm_summary && not String.contains?(@property.llm_summary, "Skipped")}>
            {@property.llm_summary}
          </span>
        </p>
        <details :if={findings(@property) != []} class="k-more">
          <summary>{@property |> findings() |> Enum.map_join(", ", fn {name, items} -> plural(length(items), name) end)}</summary>
          <div>
            <p :for={{name, items} <- findings(@property)}>
              <span class="font-semibold text-ink">{String.capitalize(name)}s:</span> {Enum.map_join(items, ", ", &readable/1)}
            </p>
          </div>
        </details>
      </div>
      <.photo src={@property.image_url} />
      <.facts property={@property} at={@property.inserted_at} />
    </li>
    """
  end

  attr :property, :map, required: true
  attr :history, :map, required: true

  defp drop_item(assigns) do
    change = Decimal.to_float(assigns.history.change_percentage)
    # change is (new - old) / old, so old is new / (1 + change)
    was = Decimal.to_float(assigns.history.price) / (1 + change / 100)
    assigns = assign(assigns, pct: Float.round(change, 1), was: was)

    ~H"""
    <li class="k-item">
      <p class="k-lead">
        <span class="k-big" style={"--w: #{scale(abs(@pct) / 25)}"}>−{abs(@pct)}%</span>
        <small>cut {ago(@history.detected_at)}</small>
      </p>
      <div class="k-body min-w-0">
        <.title property={@property} />
        <p class="k-why">Was <b>{zloty(@was)}</b></p>
      </div>
      <.photo src={@property.image_url} />
      <.facts property={@property} at={@property.inserted_at} />
    </li>
    """
  end

  attr :property, :map, required: true

  defp title(assigns) do
    ~H"""
    <a class="k-title" href={@property.url} target="_blank" rel="noopener">{@property.title}</a>
    <p class="k-place">{place(@property)}</p>
    """
  end

  attr :property, :map, required: true
  attr :at, :any, required: true

  defp facts(assigns) do
    ~H"""
    <div class="k-facts">
      <.price_line property={@property} />
      <p :if={per_sqm(@property)}>{zloty(per_sqm(@property))}/m²</p>
      <p>{size(@property)}</p>
      <p :if={@property.llm_monthly_fee}>plus {zloty(@property.llm_monthly_fee)} a month</p>
      <p>Listed {ago(@at)}</p>
      <p><.source_link url={@property.url} source={@property.source} /></p>
    </div>
    """
  end

  attr :text, :string, default: nil

  defp description(assigns) do
    ~H"""
    <details :if={@text && String.length(@text) > 50} class="k-more">
      <summary>Description</summary>
      <div class="is-text">{String.slice(@text, 0, 1000)}{if String.length(@text) > 1000, do: "…"}</div>
    </details>
    """
  end

  attr :scores, :map, required: true

  # "Below market price 24, low price per m² 12"
  defp reasons(assigns) do
    assigns =
      assign(
        assigns,
        :parts,
        Enum.filter(
          [
            {"Below market price", assigns.scores.price_vs_avg},
            {"Low price per m²", assigns.scores.price_per_sqm},
            {"Price history", assigns.scores.price_drop},
            {"Urgent wording", assigns.scores.urgency_keywords},
            {"Long on the market", assigns.scores.days_on_market},
            {"Good district", assigns.scores.district_quality}
          ],
          fn {_, points} -> (points || 0) > 0 end
        )
      )

    ~H"""
    <span :for={{{name, points}, i} <- Enum.with_index(@parts)}>{if i > 0, do: ", "}{name}&nbsp;<b>{points}</b></span>
    """
  end

  defp size(p) do
    [p.area_sqm && "#{group(p.area_sqm)} m²", p.rooms && plural(p.rooms, "room")]
    |> Enum.filter(& &1)
    |> Enum.join(", ")
  end

  # "Needs renovation, motivated seller, urgency 7"
  defp verdict(p) do
    [
      condition(p.llm_condition),
      p.llm_motivation in ["motivated", "very_motivated"] && "#{readable(p.llm_motivation)} seller",
      (p.llm_urgency || 0) >= 5 && "urgency #{p.llm_urgency} of 10"
    ]
    |> Enum.filter(& &1)
    |> Enum.join(", ")
    |> then(&Regex.replace(~r/^./u, &1, fn first -> String.upcase(first) end))
  end

  defp condition(value) when value in ["new", "good"], do: value <> " condition"
  defp condition(value) when value in [nil, "unknown"], do: nil
  defp condition(value), do: readable(value)

  defp findings(p) do
    Enum.reject(
      [{"good sign", p.llm_positive_signals}, {"red flag", p.llm_red_flags}, {"hidden cost", p.llm_hidden_costs}],
      fn {_, items} -> items in [nil, []] end
    )
  end

  defp readable(text), do: String.replace(text, "_", " ")

  # ---- What the numbers mean -----------------------------------------------

  attr :view, :string, required: true
  attr :summary, :map, default: nil
  attr :stats, :map, default: nil
  attr :updated_at, :any, default: nil
  attr :loading, :boolean, required: true

  defp about(assigns) do
    ~H"""
    <.section title={about_title(@view)} id="about-deals">
      <:note :if={@updated_at}>Checked {ago(@updated_at)}</:note>
      <:aside>
        <button type="button" class="k-btn" phx-click="refresh" disabled={@loading}>
          {if @loading, do: "Checking", else: "Check again"}
        </button>
      </:aside>

      <div :if={@view == "scored"}>
        <p class="max-w-[65ch]">
          Each listing is compared with similar ones in the same district and gets up to 120 points. Only homes in Kraków
          districts are scored.
        </p>
        <table class="k-grid mt-5 max-w-[640px]">
          <tbody>
            <tr :for={{name, points, detail} <- score_rules()}>
              <td class="font-semibold">{name}</td>
              <td class="text-mid">{detail}</td>
              <td class="is-num">{points}</td>
            </tr>
          </tbody>
        </table>
        <dl :if={@summary} class="k-figs mt-9 max-w-[640px]">
          <.fig label="Listings with a price" value={group(@summary.total_active_with_price)} />
          <.fig label="Price drops" hint="last 7 days" value={group(@summary.recent_price_drops)} />
        </dl>
      </div>

      <div :if={@view == "ai"}>
        <p class="max-w-[65ch]">
          An AI model reads each description, scores it as an investment from 0 to 10, and notes the seller's urgency, the
          condition and anything suspicious. It can be wrong, so check the ad itself.
        </p>
        <dl :if={@stats} class="k-figs mt-9">
          <.fig label="Listings read" value={group(@stats.total)} />
          <.fig label="Score 8 or more" value={group(@stats.high)} />
          <.fig label="Motivated sellers" value={group(@stats.motivated)} />
          <.fig label="Need renovation" value={group(@stats.renovation)} />
          <.fig label="Average score" value={@stats.average |> Kernel.||(Decimal.new(0)) |> Decimal.round(1) |> to_string()} />
        </dl>
      </div>

      <p :if={@view == "drops"} class="max-w-[65ch]">
        The 15 largest price cuts of the last 7 days in Kraków districts. Cuts of 70% or more are left out, because they are nearly always
        mistakes in the ad.
      </p>
    </.section>
    """
  end

  defp about_title("scored"), do: "How the points work"
  defp about_title("ai"), do: "How the AI score works"
  defp about_title("drops"), do: "How drops are found"

  defp score_rules do
    [
      {"Below market price", "up to 30", "against the local average"},
      {"Low price per m²", "up to 25", "against similar homes"},
      {"Price history", "up to 30", "several cuts 10, total cut 15, recent cut 5"},
      {"Urgent wording", "up to 10", "for example “pilne”"},
      {"Long on the market", "up to 10", "more room to negotiate"},
      {"Good district", "up to 15", "A grades 10 to 15, B grades 5 to 10, C grades 0 to 5"}
    ]
  end
end
