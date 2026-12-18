defmodule RzeczywiscieWeb.ListingComponents do
  @moduledoc """
  Parts shared by the server-rendered pages (Deals, Favorites, Stats, Admin):
  page sections, figures, filter panel fields, and the number formats that match
  the listings table in `assets/js/listing.js`.
  """
  use Phoenix.Component
  import RzeczywiscieWeb.CoreComponents, only: [icon: 1]

  @nbsp "\u00A0"

  # ---- Page parts ----------------------------------------------------------

  @doc "A page section: heading and note in the left quarter, content in the rest."
  attr :id, :string, default: nil
  attr :title, :string, required: true
  slot :note
  slot :aside, doc: "controls under the heading"
  slot :inner_block, required: true

  def section(assigns) do
    ~H"""
    <section id={@id} class="k-section">
      <div>
        <h2>{@title}</h2>
        <div :if={@note != []} class="k-note">{render_slot(@note)}</div>
        <div :if={@aside != []} class="mt-4">{render_slot(@aside)}</div>
      </div>
      <div class="min-w-0">{render_slot(@inner_block)}</div>
    </section>
    """
  end

  @doc "One figure inside a `<dl class=\"k-figs\">`."
  attr :label, :string, required: true
  attr :value, :any, required: true
  attr :hint, :string, default: nil
  attr :lead, :boolean, default: false

  def fig(assigns) do
    ~H"""
    <div class={["k-fig", @lead && "is-lead"]}>
      <dt>{@label}<small :if={@hint}>{@hint}</small></dt>
      <dd>{@value}</dd>
    </div>
    """
  end

  @doc "A share drawn as a thin bar. `pct` is 0 to 100."
  attr :pct, :any, required: true

  def meter(assigns) do
    ~H"""
    <div class="k-meter"><span style={"width: #{@pct |> max(0) |> min(100)}%"}></span></div>
    """
  end

  @doc "A row of options where one is on, for settings inside a section."
  attr :label, :string, required: true
  attr :event, :string, required: true
  attr :param, :string, default: "type"
  attr :current, :any, required: true
  attr :options, :list, required: true, doc: "list of {value, label}"

  def choice(assigns) do
    ~H"""
    <div>
      <span class="k-label mb-1.5">{@label}</span>
      <div class="k-switch is-wrap" role="group" aria-label={@label}>
        <button
          :for={{value, label} <- @options}
          type="button"
          phx-click={@event}
          {%{"phx-value-#{@param}" => value}}
          aria-pressed={to_string(@current == value)}
        >
          {label}
        </button>
      </div>
    </div>
    """
  end

  # ---- Filter panel (the Svelte twin is assets/svelte/FilterBar.svelte) -----

  attr :legend, :string, required: true
  attr :name, :string, required: true
  attr :value, :any, required: true
  attr :options, :list, required: true, doc: "list of {value, label}, the first one means no filter"
  attr :class, :string, default: nil

  def option_list(assigns) do
    ~H"""
    <fieldset class={@class}>
      <legend class="k-legend">{@legend}</legend>
      <label :for={{value, label} <- @options} class="k-opt">
        <input
          type="radio"
          name={@name}
          id={"#{@name}-#{if value == "", do: "any", else: value}"}
          value={value}
          checked={to_string(@value || "") == to_string(value)}
        />
        {label}
      </label>
    </fieldset>
    """
  end

  attr :label, :string, required: true
  attr :name, :string, required: true
  attr :value, :any, required: true
  attr :type, :string, default: "text"
  attr :placeholder, :string, default: "Any"

  def panel_input(assigns) do
    ~H"""
    <label class="k-field">
      {@label}
      <input
        id={"f-#{@name}"}
        type={@type}
        min={@type == "number" && "0"}
        name={@name}
        value={@value}
        placeholder={@placeholder}
        autocomplete="off"
        phx-debounce="400"
      />
    </label>
    """
  end

  attr :label, :string, required: true
  attr :name, :string, required: true
  attr :value, :any, required: true
  attr :options, :list, required: true, doc: "list of {value, label}"

  def panel_select(assigns) do
    ~H"""
    <label class="k-field">
      {@label}
      <select id={"f-#{@name}"} name={@name}>
        <option :for={{value, label} <- @options} value={value} selected={to_string(@value || "") == to_string(value)}>
          {label}
        </option>
      </select>
    </label>
    """
  end

  # ---- Listing parts -------------------------------------------------------

  attr :property, :map, required: true

  @doc "The price, marked when it is a monthly rent."
  def price_line(assigns) do
    ~H"""
    <strong>
      <span :if={@property.transaction_type == "wynajem"} class="k-tag is-soft mr-1 ml-0 inline-block">Rent</span>
      {zloty(@property.price)}
    </strong>
    """
  end

  attr :url, :string, required: true
  attr :source, :string, required: true

  def source_link(assigns) do
    ~H"""
    <a class="k-out" href={@url} target="_blank" rel="noopener" aria-label={"Open on #{source_name(@source)}"}>
      {source_name(@source)}<.icon name="hero-arrow-up-right-mini" class="size-4" />
    </a>
    """
  end

  attr :src, :string, default: nil

  def photo(assigns) do
    ~H"""
    <div class="k-photo">
      <img :if={@src} src={@src} alt="" loading="lazy" />
      <span :if={!@src}>No photo</span>
    </div>
    """
  end

  # ---- Words and numbers ---------------------------------------------------

  def source_name("olx"), do: "OLX"
  def source_name("otodom"), do: "Otodom"
  def source_name(other), do: other

  def offer_name("sprzedaż"), do: "Sale"
  def offer_name("wynajem"), do: "Rent"
  def offer_name(other), do: other

  def type_name("mieszkanie"), do: "Apartment"
  def type_name("dom"), do: "House"
  def type_name("pokój"), do: "Room"
  def type_name("działka"), do: "Plot"
  def type_name("garaż"), do: "Garage"
  def type_name("lokal"), do: "Premises"
  def type_name("lokal użytkowy"), do: "Commercial"
  def type_name("biuro"), do: "Office"
  def type_name("magazyn"), do: "Warehouse"
  def type_name("hala"), do: "Hall"
  def type_name(other), do: other

  @doc "Kraków, Podgórze - without repeating a district that is already in the city name."
  def place(%{city: city, district: district}) do
    city = if city in [nil, ""], do: nil, else: city

    district =
      if district in [nil, ""] or (city && String.contains?(String.downcase(city), String.downcase(district))),
        do: nil,
        else: district

    case Enum.reject([city, district], &is_nil/1) do
      [] -> "Place not given"
      parts -> Enum.join(parts, ", ")
    end
  end

  @doc "1234567 -> 1 234 567, with spaces that never wrap."
  def group(nil), do: "—"
  def group(%Decimal{} = n), do: n |> Decimal.round(0) |> Decimal.to_integer() |> group()
  def group(n) when is_float(n), do: n |> round() |> group()

  def group(n) when is_integer(n) do
    n
    |> Integer.to_string()
    |> String.replace(~r/\B(?=(\d{3})+(?!\d))/, @nbsp)
  end

  def zloty(nil), do: "Price not given"
  def zloty(n), do: group(n) <> @nbsp <> "zł"

  @doc "Price per square metre as a number, or nil when it can't be worked out."
  def per_sqm(%{price: %Decimal{} = price, area_sqm: %Decimal{} = area}) do
    if Decimal.compare(area, 0) == :gt, do: price |> Decimal.div(area) |> Decimal.to_float()
  end

  def per_sqm(_), do: nil

  def plural(1, word), do: "1 #{word}"
  def plural(n, word), do: "#{group(n)} #{word}s"

  def signed(nil), do: nil
  def signed(n) when n > 0, do: "+#{n}%"
  def signed(n) when n < 0, do: "−#{abs(n)}%"
  def signed(_), do: "0%"

  @doc "How large a number is drawn (0..1), from where a price sits against the local median."
  def weight(nil), do: 0.2
  def weight(pct), do: scale((18 - pct) / 50)

  def scale(share), do: round((share |> max(0) |> min(1)) * 6) / 6

  @doc "Time since: 12 min, 5 h, 3 d."
  def age(nil), do: "—"

  def age(%NaiveDateTime{} = at), do: at |> DateTime.from_naive!("Etc/UTC") |> age()

  def age(%DateTime{} = at) do
    case DateTime.diff(DateTime.utc_now(), at) do
      s when s < 3600 -> "#{max(div(s, 60), 1)} min"
      s when s < 86_400 -> "#{div(s, 3600)} h"
      s -> "#{div(s, 86_400)} d"
    end
  end

  def ago(nil), do: "never"

  def ago(at) do
    at = if match?(%NaiveDateTime{}, at), do: DateTime.from_naive!(at, "Etc/UTC"), else: at
    if DateTime.diff(DateTime.utc_now(), at) < 60, do: "just now", else: age(at) <> " ago"
  end
end
