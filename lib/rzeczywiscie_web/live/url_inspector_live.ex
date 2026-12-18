defmodule RzeczywiscieWeb.UrlInspectorLive do
  use RzeczywiscieWeb, :live_view
  import RzeczywiscieWeb.Layouts, only: [app: 1]
  import RzeczywiscieWeb.ListingComponents
  require Logger

  @impl true
  def mount(_params, _session, socket) do
    socket =
      socket
      |> assign(:page_title, "URL inspector, Kruk")
      |> assign(:sample_urls, [])
      |> assign(:loading, false)

    {:ok, socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.app flash={@flash} current_path={@current_path}>
      <.section title="URL inspector">
        <:note>20 active listings, to see which words their addresses contain.</:note>
        <:aside>
          <button type="button" class="k-btn is-main" phx-click="load_samples" disabled={@loading}>
            {if @loading, do: "Loading", else: "Load addresses"}
          </button>
        </:aside>
        <p :if={@sample_urls == []} class="text-mid">{if @loading, do: "Loading…", else: "Nothing loaded yet."}</p>
        <div :if={@sample_urls != []} class="k-wide overflow-x-auto">
          <table class="k-grid">
            <thead>
              <tr><th class="is-num">ID</th><th>Address</th><th>sprzedaz</th><th>wynajem</th><th>mieszkania</th></tr>
            </thead>
            <tbody>
              <tr :for={info <- @sample_urls}>
                <td class="is-num text-mid">{info.id}</td>
                <td class="break-all"><a href={info.url} target="_blank" rel="noopener" class="hover:underline">{info.url}</a></td>
                <td :for={word <- ["/sprzedaz/", "/wynajem/", "/mieszkania/"]}>
                  <b :if={String.contains?(info.url, word)} class="font-semibold">Yes</b>
                  <span :if={!String.contains?(info.url, word)} class="text-mid">No</span>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </.section>
    </.app>
    """
  end

  @impl true
  def handle_event("load_samples", _params, socket) do
    Logger.info("Loading sample URLs")

    socket = assign(socket, :loading, true)

    # Run in a task
    parent = self()
    Task.start(fn ->
      samples = get_sample_urls()
      send(parent, {:samples_loaded, samples})
    end)

    {:noreply, socket}
  end

  @impl true
  def handle_info({:samples_loaded, samples}, socket) do
    socket =
      socket
      |> assign(:loading, false)
      |> assign(:sample_urls, samples)

    {:noreply, socket}
  end

  defp get_sample_urls do
    import Ecto.Query
    alias Rzeczywiscie.Repo
    alias Rzeczywiscie.RealEstate.Property

    from(p in Property,
      where: p.active == true,
      select: %{id: p.id, url: p.url},
      limit: 20
    )
    |> Repo.all()
  end
end
