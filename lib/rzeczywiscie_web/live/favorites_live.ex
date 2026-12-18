defmodule RzeczywiscieWeb.FavoritesLive do
  use RzeczywiscieWeb, :live_view
  import RzeczywiscieWeb.Layouts, only: [app: 1]
  import RzeczywiscieWeb.ListingComponents
  alias Rzeczywiscie.RealEstate

  require Logger

  @impl true
  def mount(_params, _session, socket) do
    user_id = get_or_create_user_id(socket)
    favorites = load_favorites(user_id)

    socket =
      socket
      |> assign(:page_title, "Favorites, Kruk")
      |> assign(:user_id, user_id)
      |> assign(:favorites, favorites)
      |> assign(:sort_by, "added")
      |> assign(:editing_notes, nil)

    {:ok, socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.app flash={@flash} current_path={@current_path}>
      <h1 class="sr-only">Favorites</h1>

      <section class="k-bar is-plain" aria-label="Favorites">
        <p class="k-count"><b>{length(@favorites)}</b> {if length(@favorites) == 1, do: "favorite", else: "favorites"}</p>
        <p :if={@favorites != []} class="text-mid">{summary(@favorites)}</p>
        <div :if={length(@favorites) > 1} class="k-switch" role="group" aria-label="Sort by">
          <button
            :for={{by, label} <- [{"added", "Added"}, {"price_asc", "Lowest price"}, {"price_desc", "Highest price"}, {"area", "Largest"}]}
            type="button"
            phx-click="sort"
            phx-value-by={by}
            aria-pressed={to_string(@sort_by == by)}
          >
            {label}
          </button>
        </div>
      </section>

      <div class="k-page">
        <p :if={@favorites == []} class="k-empty">
          Nothing saved yet. Press the star next to a listing to keep it here.
          <.link href={~p"/real-estate"} class="k-link">Browse properties</.link>
        </p>

        <ul class="k-list">
          <li :for={favorite <- sort_favorites(@favorites, @sort_by)} id={"favorite-#{favorite.id}"} class="k-item">
            <% p = favorite.property %>
            <p class="k-lead">
              <span class="k-big" style={"--w: #{weight(p.price_vs_median)}"}>{group(per_sqm(p))}</span>
              <small>zł/m²{if p.price_vs_median, do: ", #{signed(p.price_vs_median)} vs median"}</small>
            </p>
            <div class="k-body min-w-0">
              <p class="k-title">
                <a href={p.url} target="_blank" rel="noopener">{p.title}</a>
                <span :if={!p.active} class="k-tag is-soft inline-block">Offline</span>
              </p>
              <p class="k-place">{place(p)}</p>

              <form
                :if={@editing_notes == favorite.id}
                id={"notes-#{favorite.id}"}
                phx-submit="save_notes"
                class="mt-2 flex max-w-xl flex-wrap items-end gap-2"
              >
                <input type="hidden" name="favorite_id" value={favorite.id} />
                <label class="k-label min-w-40 flex-1">
                  Note
                  <input type="text" name="notes" value={favorite.notes} class="k-input" phx-mounted={Phoenix.LiveView.JS.focus()} />
                </label>
                <button type="submit" class="k-btn is-main !min-h-10">Save</button>
                <button type="button" class="k-btn !min-h-10" phx-click="cancel_edit">Cancel</button>
              </form>
              <div :if={@editing_notes != favorite.id} class="mt-2 max-w-[68ch]">
                <p :if={favorite.notes not in [nil, ""]} class="break-words">{favorite.notes}</p>
                <p class="mt-1 flex gap-5">
                  <button type="button" class="k-link !font-medium" phx-click="edit_notes" phx-value-id={favorite.id}>
                    {if favorite.notes in [nil, ""], do: "Add a note", else: "Edit note"}
                  </button>
                  <button type="button" class="k-link !font-medium" phx-click="remove_favorite" phx-value-id={p.id}>
                    Remove
                  </button>
                </p>
              </div>
            </div>
            <.photo src={p.image_url} />
            <div class="k-facts">
              <.price_line property={p} />
              <p>{facts(p)}</p>
              <p><.source_link url={p.url} source={p.source} /></p>
              <p>Saved {Calendar.strftime(favorite.inserted_at, "%Y-%m-%d")}</p>
            </div>
          </li>
        </ul>
      </div>
    </.app>
    """
  end

  # "3 for sale worth 2 140 000 zł, 1 for rent"
  defp summary(favorites) do
    sale = Enum.filter(favorites, &(&1.property.transaction_type == "sprzedaż"))
    rent = Enum.count(favorites, &(&1.property.transaction_type == "wynajem"))

    total =
      sale
      |> Enum.map(&(&1.property.price || Decimal.new(0)))
      |> Enum.reduce(Decimal.new(0), &Decimal.add/2)

    [sale != [] && "#{length(sale)} for sale worth #{zloty(total)}", rent > 0 && "#{rent} for rent"]
    |> Enum.filter(& &1)
    |> Enum.join(", ")
  end

  defp facts(p) do
    [
      p.area_sqm && "#{group(p.area_sqm)} m²",
      p.rooms && plural(p.rooms, "room"),
      p.property_type && type_name(p.property_type)
    ]
    |> Enum.filter(& &1)
    |> Enum.join(", ")
  end

  @impl true
  def handle_event("remove_favorite", %{"id" => property_id}, socket) do
    property_id = String.to_integer(property_id)
    RealEstate.remove_favorite(property_id, socket.assigns.user_id)

    socket =
      socket
      |> assign(:favorites, load_favorites(socket.assigns.user_id))
      |> put_flash(:info, "Removed from favorites")

    {:noreply, socket}
  end

  @impl true
  def handle_event("sort", %{"by" => sort_by}, socket) do
    {:noreply, assign(socket, :sort_by, sort_by)}
  end

  @impl true
  def handle_event("edit_notes", %{"id" => id}, socket) do
    {:noreply, assign(socket, :editing_notes, String.to_integer(id))}
  end

  @impl true
  def handle_event("cancel_edit", _params, socket) do
    {:noreply, assign(socket, :editing_notes, nil)}
  end

  @impl true
  def handle_event("save_notes", %{"favorite_id" => favorite_id, "notes" => notes}, socket) do
    favorite_id = String.to_integer(favorite_id)

    case RealEstate.update_favorite_notes(favorite_id, notes) do
      {:ok, _} ->
        socket =
          socket
          |> assign(:favorites, load_favorites(socket.assigns.user_id))
          |> assign(:editing_notes, nil)
          |> put_flash(:info, "Notes saved")

        {:noreply, socket}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Failed to save notes")}
    end
  end

  defp load_favorites(user_id) do
    RealEstate.list_favorites(user_id)
  end

  defp sort_favorites(favorites, "added"), do: favorites
  defp sort_favorites(favorites, "price_asc") do
    Enum.sort_by(favorites, fn f -> f.property.price || Decimal.new(0) end, Decimal)
  end
  defp sort_favorites(favorites, "price_desc") do
    Enum.sort_by(favorites, fn f -> f.property.price || Decimal.new(0) end, {:desc, Decimal})
  end
  defp sort_favorites(favorites, "area") do
    Enum.sort_by(favorites, fn f -> f.property.area_sqm || Decimal.new(0) end, {:desc, Decimal})
  end
  defp sort_favorites(favorites, _), do: favorites

  defp get_or_create_user_id(socket) do
    # Priority: user_agent (most persistent) > peer IP > fallback
    user_id = get_user_agent_id(socket) || get_peer_ip_id(socket) || get_fallback_id()
    Logger.debug("Favorites page - Generated user_id: #{user_id}")
    user_id
  end

  defp get_user_agent_id(socket) do
    case get_connect_info(socket, :user_agent) do
      ua when is_binary(ua) and byte_size(ua) > 0 ->
        user_id = :crypto.hash(:md5, ua)
          |> Base.encode16()
          |> String.slice(0, 16)
        Logger.debug("Favorites page - Using user_agent ID: #{user_id}")
        user_id
      _ ->
        Logger.debug("Favorites page - No user_agent available")
        nil
    end
  end

  defp get_peer_ip_id(socket) do
    case get_connect_info(socket, :peer_data) do
      %{address: address} when is_tuple(address) ->
        user_id = address
          |> :inet.ntoa()
          |> to_string()
          |> then(&:crypto.hash(:md5, &1))
          |> Base.encode16()
          |> String.slice(0, 16)
        Logger.debug("Favorites page - Using peer IP ID: #{user_id}")
        user_id
      _ ->
        Logger.debug("Favorites page - No peer data available")
        nil
    end
  end

  defp get_fallback_id do
    # Pure random - will NOT persist across sessions
    user_id = :crypto.strong_rand_bytes(8)
      |> Base.encode16()
    Logger.debug("Favorites page - Using fallback random ID: #{user_id}")
    user_id
  end
end
