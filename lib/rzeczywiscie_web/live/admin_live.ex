defmodule RzeczywiscieWeb.AdminLive do
  @moduledoc """
  Simplified Admin dashboard showing automation status and manual triggers.
  Most tasks are now automated - this page shows status and allows manual runs if needed.
  """
  
  use RzeczywiscieWeb, :live_view
  import RzeczywiscieWeb.Layouts, only: [app: 1]
  import RzeczywiscieWeb.ListingComponents
  import Ecto.Query
  require Logger
  alias Rzeczywiscie.Alerts
  alias Rzeczywiscie.Repo
  alias Rzeczywiscie.RealEstate
  alias Rzeczywiscie.RealEstate.Property
  alias Rzeczywiscie.RealEstate.Voivodeships
  alias Rzeczywiscie.Services.Jev

  @impl true
  def mount(_params, _session, socket) do
    # Poll the job queue while the page is open (nothing broadcasts job
    # state, and a 5s indexed query on oban_jobs is cheap)
    if connected?(socket) do
      :timer.send_interval(5_000, :tick_jobs)
    end
    
    socket =
      socket
      |> assign(:page_title, "Admin, Kruk")
      |> assign(:dev_routes, Application.get_env(:rzeczywiscie, :dev_routes, false))
      |> assign(:stats, get_stats())
      |> assign(:job_status, get_job_status())
      |> assign(:running_task, nil)
      |> assign(:task_result, nil)
      |> assign(:show_manual, false)
      |> assign(:prop_search, "")
      |> assign(:prop_page, 1)
      |> assign(:queue, get_queue_snapshot())
      |> assign(:cron_schedule, get_cron_schedule())
      |> assign(:alert_error, nil)
      |> assign(:mail_configured, Alerts.configured?())
      |> assign(:alert_recipient, Alerts.alert_recipient())
      |> load_alerts()
      |> load_admin_properties()

    {:ok, socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.app flash={@flash} current_path={@current_path}>
      <h1 class="sr-only">Admin</h1>

      <section class="k-bar is-plain" aria-label="Page">
        <p class="k-count">Everything here runs by itself</p>
        <div class="k-tools"><button type="button" class="k-btn" phx-click="refresh">Refresh</button></div>
      </section>

      <.section title="Status">
        <dl class="k-figs">
          <.fig lead label="Active listings" hint={"OLX #{group(@stats.olx)}, Otodom #{group(@stats.otodom)}"} value={group(@stats.active)} />
          <.fig label="On the map" value={"#{@stats.geocoded_pct}%"} />
          <.fig label="Read by AI" value={group(@stats.llm_analyzed)} />
          <.fig label="Stale" hint="not seen for 4 days" value={group(@stats.stale)} />
          <.fig label="Duplicates" value={group(@stats.duplicates)} />
        </dl>
      </.section>

      <.section title="Automatic tasks">
        <div class="k-wide overflow-x-auto">
          <table class="k-grid">
            <thead>
              <tr><th>Task</th><th>Runs</th><th>Now</th><th class="is-num">Last finished</th></tr>
            </thead>
            <tbody>
              <tr :for={{task, runs, now, last} <- automatic_tasks(@stats, @job_status)}>
                <td class="font-semibold whitespace-nowrap">{task}</td>
                <td>{runs}</td>
                <td>{now}</td>
                <td class="is-num text-mid">{last && ago(last)}</td>
              </tr>
            </tbody>
          </table>
        </div>
      </.section>

      <.section id="job-queue" title="Job queue">
        <:note>Updates every 5 seconds.</:note>
        <dl class="k-figs">
          <.fig label="Running" value={queue_count(@queue, "executing")} />
          <.fig label="Queued" value={queue_count(@queue, "available")} />
          <.fig label="Scheduled" value={queue_count(@queue, "scheduled")} />
          <.fig label="Retrying" value={queue_count(@queue, "retryable")} />
          <.fig label="Given up" value={queue_count(@queue, "discarded")} />
        </dl>

        <div :if={@queue.executing != []} class="mt-9">
          <h3>Running now</h3>
          <ul class="grid gap-3">
            <li :for={job <- @queue.executing}>
              <p class="flex flex-wrap items-baseline gap-x-3">
                <b class="font-semibold">{short_worker(job.worker)}</b>
                <span class="text-mid">queue {job.queue}</span>
                <span class="text-mid">{format_args(job.args)}</span>
                <span class="ml-auto">
                  {job.running_for}<span :if={job.attempt > 1}>, attempt {job.attempt}/{job.max_attempts}</span>
                </span>
              </p>
              <p :if={job.meta["progress"]}>{job.meta["progress"]}</p>
              <p :if={job.retry_error} class="break-words text-mid">The previous attempt failed: {job.retry_error}</p>
            </li>
          </ul>
        </div>

        <div :if={@queue.retryable != []} class="mt-9">
          <h3>Failing — waiting to retry</h3>
          <ul class="grid gap-3">
            <li :for={job <- @queue.retryable}>
              <p class="flex flex-wrap items-baseline gap-x-3">
                <.icon name="hero-exclamation-triangle-mini" class="size-4 self-center" />
                <b class="font-semibold">{short_worker(job.worker)}</b>
                <span class="text-mid">{format_args(job.args)}</span>
                <span class="ml-auto">attempt {job.attempt}/{job.max_attempts}, retry {job.retry_in}</span>
              </p>
              <p :if={job.last_error} class="break-words">{job.last_error}</p>
            </li>
          </ul>
        </div>

        <div :if={@queue.finished != []} class="mt-9">
          <h3>Recently finished</h3>
          <ul class="grid gap-2">
            <li :for={job <- @queue.finished}>
              <p class="flex flex-wrap items-baseline gap-x-3">
                <.icon
                  name={if job.state == "completed", do: "hero-check-mini", else: "hero-exclamation-triangle-mini"}
                  class="size-4 self-center"
                />
                <span class="sr-only">{job.state}</span>
                <b class="font-semibold">{short_worker(job.worker)}</b>
                <span class="text-mid">{format_args(job.args)}</span>
                <span :if={job.meta["progress"]}>{job.meta["progress"]}</span>
                <span class="ml-auto whitespace-nowrap text-mid">
                  <span :if={job.took}>took {job.took}, </span>{job.ago}
                </span>
              </p>
              <p :if={job.fail_error} class="break-words">{job.fail_error}</p>
            </li>
          </ul>
        </div>

        <div :if={@cron_schedule != []} class="mt-9">
          <h3>Next runs</h3>
          <table class="k-grid">
            <tbody>
              <tr :for={entry <- @cron_schedule}>
                <td class="whitespace-nowrap">{entry.eta}</td>
                <td><b class="font-semibold">{entry.worker}</b> <span class="text-mid">{format_args(entry.args)}</span></td>
                <td class="is-num text-mid">{Calendar.strftime(entry.next_at, "%H:%M UTC")}</td>
              </tr>
            </tbody>
          </table>
        </div>
      </.section>

      <.section title="Run something now">
        <:note>All of these already run on a schedule. Start one by hand only when you can't wait.</:note>
        <button type="button" class="k-btn" phx-click="toggle_manual" aria-expanded={to_string(@show_manual)}>
          {if @show_manual, do: "Hide tasks", else: "Show tasks"}
          <.icon name="hero-chevron-down-mini" class={["size-5 transition-transform", @show_manual && "rotate-180"]} />
        </button>
        <div :if={@show_manual} class="mt-5">
          <div class="flex flex-wrap gap-2">
            <button
              :for={{task, label} <- manual_tasks()}
              type="button"
              class="k-btn"
              phx-click="run_task"
              phx-value-task={task}
              disabled={@running_task != nil}
            >
              {if @running_task == task, do: "#{label}, running", else: label}
            </button>
          </div>
          <p :if={@task_result} class="mt-5 flex items-center gap-2 font-semibold" role="status">
            <.icon name="hero-check-mini" class="size-5" />{@task_result}
          </p>
        </div>
      </.section>

      <.section :if={@stats.llm_analyzed > 0} title="AI analysis">
        <:note><.link href={~p"/deals?view=ai"} class="k-link">See the listings</.link></:note>
        <dl class="k-figs">
          <.fig label="Score 8 or more" value={group(@stats.llm_high_score)} />
          <.fig label="Very motivated sellers" value={group(@stats.llm_motivated)} />
          <.fig label="Need renovation" value={group(@stats.llm_renovation)} />
          <.fig label="Average score" value={@stats.llm_avg_score} />
        </dl>
      </.section>

      <.section id="email-alerts" title="Email alerts">
        <:note>
          <span :if={@mail_configured}>Sent to {@alert_recipient}, at 40 minutes past the hour.</span>
          <span :if={!@mail_configured}>
            Mail is not set up. Set MAIL_SMTP_HOST, MAIL_SMTP_USERNAME, MAIL_SMTP_PASSWORD, MAIL_FROM and ALERT_EMAIL_TO to
            start sending. Until then alerts keep collecting matches, and nothing is lost.
          </span>
        </:note>
        <:aside>
          <div :if={@mail_configured} class="flex flex-wrap gap-2">
            <button type="button" class="k-btn" phx-click="run_task" phx-value-task="alert_test" disabled={@running_task != nil}>
              Send test
            </button>
            <button type="button" class="k-btn" phx-click="run_task" phx-value-task="alerts" disabled={@running_task != nil}>
              Run now
            </button>
          </div>
        </:aside>

        <p :if={@alerts == []} class="text-mid">No alerts yet. Each new listing that matches an alert is emailed once.</p>
        <div :if={@alerts != []} class="k-wide overflow-x-auto">
          <table class="k-grid">
            <thead>
              <tr>
                <th>Alert</th>
                <th>Looks for</th>
                <th class="is-num">Waiting</th>
                <th class="is-num">Sent</th>
                <th>Last email</th>
                <th><span class="sr-only">Actions</span></th>
              </tr>
            </thead>
            <tbody>
              <tr :for={alert <- @alerts}>
                <td class="font-semibold">
                  {alert.name}<span :if={!alert.enabled} class="k-tag is-soft inline-block">paused</span>
                </td>
                <td>{criteria_summary(alert.criteria)}</td>
                <td class="is-num font-semibold">{alert.pending}</td>
                <td class="is-num text-mid">{alert.notified_count}</td>
                <td class="whitespace-nowrap text-mid">{format_alert_time(alert.last_notified_at)}</td>
                <td>
                  <div class="flex justify-end gap-1.5">
                    <button type="button" class="k-btn is-small" phx-click="alert_toggle" phx-value-id={alert.id}>
                      {if alert.enabled, do: "Pause", else: "Enable"}
                    </button>
                    <button type="button" class="k-btn is-small" phx-click="alert_run" phx-value-id={alert.id}>Run</button>
                    <button
                      type="button"
                      class="k-btn is-small"
                      phx-click="alert_delete"
                      phx-value-id={alert.id}
                      data-confirm={"Delete alert \"#{alert.name}\"?"}
                    >
                      Delete
                    </button>
                  </div>
                </td>
              </tr>
            </tbody>
          </table>
        </div>

        <h3 class="mt-10">New alert</h3>
        <form id="alert-form" phx-submit="alert_create" class="grid grid-cols-2 gap-x-4 gap-y-4 min-[1181px]:grid-cols-4">
          <label class="k-label col-span-2">
            Name <input id="alert-name" type="text" name="name" required placeholder="Cheap flats in Rzeszów" class="k-input" />
          </label>
          <label class="k-label">
            Region
            <select id="alert-region" name="voivodeship" class="k-input">
              <option value="">Any</option>
              <option :for={region <- Voivodeships.all()} value={region.name}>{region.label}</option>
            </select>
          </label>
          <label class="k-label">
            City <input id="alert-city" type="text" name="city" placeholder="Any" class="k-input" />
          </label>
          <label class="k-label">
            Offer
            <select id="alert-transaction" name="transaction_type" class="k-input">
              <option value="">Both</option>
              <option value="sprzedaż">Sale</option>
              <option value="wynajem">Rent</option>
            </select>
          </label>
          <label class="k-label">
            Type
            <select id="alert-property" name="property_type" class="k-input">
              <option value="">Any</option>
              <option :for={type <- ["mieszkanie", "dom", "działka", "pokój", "lokal użytkowy"]} value={type}>{type_name(type)}</option>
            </select>
          </label>
          <label class="k-label">
            Highest price, zł
            <input id="alert-max-price" type="number" name="max_price" min="0" step="1000" placeholder="Any" class="k-input" />
          </label>
          <label class="k-label">
            Smallest area, m²
            <input id="alert-min-area" type="number" name="min_area" min="0" step="1" placeholder="Any" class="k-input" />
          </label>
          <label :for={{field, label} <- [{"jev_yes", "Jev says yes"}, {"jev_no", "Jev says no"}]} class="k-label col-span-2">
            {label}
            <select id={"alert-#{field}"} name={"#{field}[]"} multiple size="4" class="k-input">
              <option :for={id <- Jev.noul_ids()} value={id}>{String.replace(id, "_", " ")}</option>
            </select>
          </label>
          <label class="k-label col-span-2">
            Also include listings from the last days
            <input id="alert-backfill" type="number" name="backfill_days" min="0" max="90" step="1" placeholder="0" class="k-input" />
          </label>
          <div class="col-span-2 flex items-end"><button type="submit" class="k-btn is-main">Add alert</button></div>
          <p :if={@alert_error} class="col-span-full flex items-center gap-2 font-semibold" role="alert">
            <.icon name="hero-exclamation-triangle-mini" class="size-5" />{@alert_error}
          </p>
        </form>
      </.section>

      <.section title="All listings">
        <:note>{group(@prop_total)} found, inactive ones included.</:note>
        <:aside>
          <form id="admin-search" phx-change="prop_search" phx-submit="prop_search">
            <label class="k-label">
              Title, description or city
              <input type="search" name="search" value={@prop_search} phx-debounce="300" autocomplete="off" class="k-input" />
            </label>
          </form>
        </:aside>
        <p :if={@admin_properties == []} class="text-mid">No listings found.</p>
        <div :if={@admin_properties != []} class="k-wide overflow-x-auto">
          <table class="k-grid">
            <thead>
              <tr>
                <th>Title</th>
                <th class="is-num">Price</th>
                <th>City</th>
                <th>Source</th>
                <th>Added</th>
                <th>Status</th>
                <th><span class="sr-only">Actions</span></th>
              </tr>
            </thead>
            <tbody>
              <tr :for={property <- @admin_properties}>
                <td class="min-w-52">
                  <a href={property.url} target="_blank" rel="noopener" class="font-semibold hover:underline">{property.title}</a>
                </td>
                <td class="is-num">{price_cell(property)}</td>
                <td>{property.city || "—"}</td>
                <td>{source_name(property.source)}</td>
                <td class="whitespace-nowrap text-mid">{Calendar.strftime(property.inserted_at, "%Y-%m-%d")}</td>
                <td class={!property.active && "text-mid"}>{if property.active, do: "Active", else: "Inactive"}</td>
                <td>
                  <div class="flex justify-end gap-1.5">
                    <button type="button" class="k-btn is-small" phx-click="prop_toggle_active" phx-value-id={property.id}>
                      {if property.active, do: "Deactivate", else: "Activate"}
                    </button>
                    <button
                      type="button"
                      class="k-btn is-small"
                      phx-click="prop_delete"
                      phx-value-id={property.id}
                      data-confirm="Delete this property permanently?"
                    >
                      Delete
                    </button>
                  </div>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
        <nav :if={@prop_pages > 1} class="k-pages !pl-0" aria-label="Pages of listings">
          <button type="button" class="k-btn" phx-click="prop_page" phx-value-dir="prev" disabled={@prop_page <= 1}>Previous</button>
          <p>Page {@prop_page} of {@prop_pages}</p>
          <button type="button" class="k-btn" phx-click="prop_page" phx-value-dir="next" disabled={@prop_page >= @prop_pages}>Next</button>
        </nav>
      </.section>

      <.section title="Tools">
        <ul class="flex flex-wrap gap-x-6 gap-y-2">
          <li><.link href={~p"/url-inspector"} class="k-link">URL inspector</.link></li>
          <li :if={@dev_routes}><a href="/dev/dashboard" target="_blank" class="k-link">Phoenix dashboard</a></li>
        </ul>
      </.section>
    </.app>
    """
  end

  # {task, when it runs, what is waiting, last finished}
  defp automatic_tasks(stats, status) do
    [
      {"Scraping", "OLX every 6 hours, with details every 8. Otodom every 6 hours", nil, status.last_scrape},
      {"Finding locations", "Every hour", "#{group(stats.pending_geocode)} waiting", status.last_geocode},
      {"AI analysis", "Every 6 hours, 30 listings",
       "#{group(stats.pending_llm)} waiting, #{group(stats.pending_jev)} waiting for Jev", status.last_llm},
      {"Price tracking", "Every 2 hours", "#{plural(stats.price_drops_7d, "drop")} in the last 7 days", nil},
      {"Maintenance", "Daily at 4:00. Duplicates, types, missing data", nil, nil},
      {"Stale cleanup", "Daily at 5:00. Switches off listings not seen for 4 days", nil, nil}
    ]
  end

  defp manual_tasks do
    [
      {"scrape_olx", "Scrape OLX"},
      {"scrape_otodom", "Scrape Otodom"},
      {"geocode", "Find 50 locations"},
      {"llm", "AI analysis"},
      {"jev", "Jev analysis"},
      {"maintenance", "Maintenance"},
      {"cleanup", "Mark stale"},
      {"dedup", "Remove duplicates"},
      {"fix_types", "Fix sale and rent types"},
      {"clear_prices", "Clear bad prices"},
      {"price_positions", "Recompute medians"}
    ]
  end

  @impl true
  def handle_event("refresh", _params, socket) do
    {:noreply, 
      socket
      |> assign(:stats, get_stats())
      |> assign(:job_status, get_job_status())
    }
  end

  @impl true
  def handle_event("toggle_manual", _params, socket) do
    {:noreply, assign(socket, :show_manual, !socket.assigns.show_manual)}
  end

  @impl true
  def handle_event("prop_search", %{"search" => search}, socket) do
    {:noreply,
     socket
     |> assign(:prop_search, search)
     |> assign(:prop_page, 1)
     |> load_admin_properties()}
  end

  @impl true
  def handle_event("prop_page", %{"dir" => dir}, socket) do
    page =
      case dir do
        "prev" -> max(socket.assigns.prop_page - 1, 1)
        _ -> min(socket.assigns.prop_page + 1, max(socket.assigns.prop_pages, 1))
      end

    {:noreply, socket |> assign(:prop_page, page) |> load_admin_properties()}
  end

  @impl true
  def handle_event("prop_toggle_active", %{"id" => id}, socket) do
    case RealEstate.get_property(id) do
      nil ->
        {:noreply, socket}

      property ->
        {:ok, _} = RealEstate.update_property(property, %{active: !property.active})
        {:noreply, socket |> load_admin_properties() |> assign(:stats, get_stats())}
    end
  end

  @impl true
  def handle_event("prop_delete", %{"id" => id}, socket) do
    case RealEstate.get_property(id) do
      nil ->
        {:noreply, socket}

      property ->
        {:ok, _} = RealEstate.delete_property(property)
        {:noreply, socket |> load_admin_properties() |> assign(:stats, get_stats())}
    end
  end

  @impl true
  def handle_event("alert_create", params, socket) do
    criteria =
      Map.take(params, [
        "voivodeship",
        "city",
        "transaction_type",
        "property_type",
        "max_price",
        "min_area",
        "jev_yes",
        "jev_no"
      ])

    attrs = %{name: Map.get(params, "name"), criteria: criteria}

    # Backfill starts the alert N days back instead of at the newest listing
    attrs =
      case Integer.parse(Map.get(params, "backfill_days", "")) do
        {days, ""} when days > 0 -> Map.put(attrs, :since_property_id, RealEstate.max_property_id(days))
        _ -> attrs
      end

    case Alerts.create_alert(attrs) do
      {:ok, _alert} ->
        {:noreply, socket |> assign(:alert_error, nil) |> load_alerts()}

      {:error, changeset} ->
        {:noreply, assign(socket, :alert_error, changeset_message(changeset))}
    end
  end

  @impl true
  def handle_event("alert_toggle", %{"id" => id}, socket) do
    case Alerts.get_alert(id) do
      nil -> {:noreply, socket}
      alert ->
        {:ok, _} = Alerts.toggle_alert(alert)
        {:noreply, load_alerts(socket)}
    end
  end

  @impl true
  def handle_event("alert_delete", %{"id" => id}, socket) do
    case Alerts.get_alert(id) do
      nil -> {:noreply, socket}
      alert ->
        {:ok, _} = Alerts.delete_alert(alert)
        {:noreply, load_alerts(socket)}
    end
  end

  @impl true
  def handle_event("alert_run", %{"id" => id}, socket) do
    {:ok, _job} = Rzeczywiscie.Workers.AlertWorker.trigger(alert_id: String.to_integer(id))

    {:noreply,
     socket
     |> assign(:task_result, "Alert run queued. Progress is shown under Job queue.")
     |> assign(:queue, get_queue_snapshot())}
  end

  @impl true
  def handle_event("run_task", %{"task" => task}, socket) do
    socket = 
      socket
      |> assign(:running_task, task)
      |> assign(:task_result, nil)
    
    parent = self()
    Task.start(fn ->
      result = run_task(task)
      send(parent, {:task_complete, result})
    end)
    
    {:noreply, socket}
  end

  @impl true
  def handle_info(:tick_jobs, socket) do
    {:noreply,
     socket
     |> assign(:queue, get_queue_snapshot())
     |> assign(:cron_schedule, get_cron_schedule())}
  end

  @impl true
  def handle_info({:task_complete, result}, socket) do
    {:noreply, 
      socket
      |> assign(:running_task, nil)
      |> assign(:task_result, result)
      |> assign(:stats, get_stats())
      |> assign(:queue, get_queue_snapshot())
    }
  end

  # Pipeline actions go through each worker's trigger/1 so they run as real
  # Oban jobs — visible in the Job Queue panel with args and live runtime
  # (the old inline runs were invisible to it).
  defp run_task("scrape_olx") do
    {:ok, _job} = Rzeczywiscie.Workers.OlxScraperWorker.trigger(pages: 3, enrich: true)
    "OLX scrape queued (3 pages per region, #{covered_regions()}, enriched). Progress is shown under Job queue."
  end

  defp run_task("scrape_otodom") do
    {:ok, _job} = Rzeczywiscie.Workers.OtodomScraperWorker.trigger(pages: 3, enrich: true)
    "Otodom scrape queued (3 pages per search, #{covered_regions()}, enriched). Progress is shown under Job queue."
  end

  defp run_task("geocode") do
    {:ok, _job} = Rzeczywiscie.Workers.GeocodingWorker.trigger(batch_size: 50, delay_ms: 500)
    "Geocoding queued (batch of 50). Progress is shown under Job queue."
  end

  defp run_task("llm") do
    {:ok, _job} = Rzeczywiscie.Workers.LLMAnalysisWorker.trigger(limit: 30)
    "LLM analysis queued (30 properties). Progress is shown under Job queue."
  end

  defp run_task("jev") do
    {:ok, _job} = Rzeczywiscie.Workers.LLMAnalysisWorker.trigger(jev_only: true, jev_limit: 1000)
    "Jev analysis queued (up to 1000 GPT-analyzed listings). Progress is shown under Job queue."
  end

  defp run_task("maintenance") do
    {:ok, _job} = Rzeczywiscie.Workers.DataMaintenanceWorker.trigger()
    "Maintenance job queued. Progress is shown under Job queue."
  end

  defp run_task("cleanup") do
    {:ok, _job} = Rzeczywiscie.Workers.CleanupWorker.trigger(hours: 96)
    "Stale cleanup queued (96h threshold). Progress is shown under Job queue."
  end

  defp run_task("alerts") do
    {:ok, _job} = Rzeczywiscie.Workers.AlertWorker.trigger()
    "Alert run queued. Progress is shown under Job queue."
  end

  defp run_task("alert_test") do
    case Alerts.send_test_email() do
      {:ok, _} -> "Test email sent to #{Alerts.alert_recipient()}"
      {:error, :not_configured} -> "Mail is not configured. Set MAIL_SMTP_* and ALERT_EMAIL_TO"
      {:error, reason} -> "Test email failed: #{inspect(reason)}"
    end
  end

  defp run_task("dedup") do
    {:ok, count} = RealEstate.remove_duplicate_properties()
    "Removed #{count} duplicate properties"
  end

  defp run_task("fix_types") do
    {:ok, %{sales_to_rent: s2r, rent_to_sales: r2s}} =
      RealEstate.fix_misclassified_transaction_types()

    "Fixed types: #{s2r} sale→rent, #{r2s} rent→sale"
  end

  defp run_task("clear_prices") do
    {:ok, count} = RealEstate.clear_invalid_prices()
    "Cleared #{count} invalid prices"
  end

  defp run_task("price_positions") do
    RealEstate.update_price_positions()
    "Price positions recomputed"
  end

  # phx-value-task is client-controlled — don't crash on unknown values
  defp run_task(other), do: "Unknown task: #{inspect(other)}"

  defp covered_regions do
    Rzeczywiscie.RealEstate.Voivodeships.all()
    |> Enum.map(& &1.label)
    |> Enum.join(" + ")
  end

  defp get_stats do
    active = Repo.aggregate(from(p in Property, where: p.active == true), :count, :id)
    olx = Repo.aggregate(from(p in Property, where: p.active == true and p.source == "olx"), :count, :id)
    otodom = Repo.aggregate(from(p in Property, where: p.active == true and p.source == "otodom"), :count, :id)
    
    geocoded = Repo.aggregate(
      from(p in Property, where: p.active == true and not is_nil(p.latitude)),
      :count, :id
    )
    geocoded_pct = if active > 0, do: round(geocoded / active * 100), else: 0
    
    pending_geocode = Repo.aggregate(
      from(p in Property, where: p.active == true and is_nil(p.latitude)),
      :count, :id
    )
    
    llm_analyzed = Repo.aggregate(
      from(p in Property, where: p.active == true and not is_nil(p.llm_analyzed_at)),
      :count, :id
    )
    
    pending_llm = Repo.aggregate(
      from(p in Property, 
        where: p.active == true and 
               is_nil(p.llm_analyzed_at) and 
               not is_nil(p.description) and 
               fragment("length(?)", p.description) > 100
      ),
      :count, :id
    )
    
    cutoff = DateTime.utc_now() |> DateTime.add(-96 * 3600, :second)
    stale = Repo.aggregate(
      from(p in Property, where: p.active == true and p.last_seen_at < ^cutoff),
      :count, :id
    )
    
    duplicate_query = """
    SELECT COUNT(*) FROM (
      SELECT url FROM properties WHERE url IS NOT NULL GROUP BY url HAVING COUNT(*) > 1
    ) as dupes
    """
    duplicates = case Ecto.Adapters.SQL.query(Repo, duplicate_query, []) do
      {:ok, %{rows: [[count]]}} -> count
      _ -> 0
    end
    
    # Price drops in last 7 days
    week_ago = DateTime.utc_now() |> DateTime.add(-7 * 24 * 3600, :second)
    price_drops_7d = Repo.aggregate(
      from(ph in Rzeczywiscie.RealEstate.PriceHistory,
        where: ph.detected_at >= ^week_ago and ph.change_percentage < 0
      ),
      :count, :id
    )
    
    # LLM stats
    llm_high_score = Repo.aggregate(
      from(p in Property, where: p.active == true and p.llm_investment_score >= 8),
      :count, :id
    )
    llm_motivated = Repo.aggregate(
      from(p in Property, where: p.active == true and p.llm_motivation == "very_motivated"),
      :count, :id
    )
    llm_renovation = Repo.aggregate(
      from(p in Property, where: p.active == true and p.llm_condition == "needs_renovation"),
      :count, :id
    )
    llm_avg = Repo.one(
      from(p in Property,
        where: p.active == true and not is_nil(p.llm_investment_score),
        select: avg(p.llm_investment_score)
      )
    )
    llm_avg_score = if llm_avg, do: Float.round(Decimal.to_float(llm_avg), 1), else: 0

    # The set the Jev step works through: active listings with a description
    pending_jev = Repo.aggregate(
      from(p in Property,
        where: p.active == true and
               not is_nil(p.description) and
               fragment("length(?)", p.description) > 50 and
               is_nil(p.jev_analyzed_at)
      ),
      :count, :id
    )

    %{
      active: active,
      olx: olx,
      otodom: otodom,
      geocoded_pct: geocoded_pct,
      pending_geocode: pending_geocode,
      llm_analyzed: llm_analyzed,
      pending_llm: pending_llm,
      stale: stale,
      duplicates: duplicates,
      price_drops_7d: price_drops_7d,
      llm_high_score: llm_high_score,
      llm_motivated: llm_motivated,
      llm_renovation: llm_renovation,
      llm_avg_score: llm_avg_score,
      pending_jev: pending_jev
    }
  end

  @prop_page_size 20

  # Alerts carry their pending count so the table shows what each one is
  # holding; the count is one indexed query per alert and there are few of them.
  defp load_alerts(socket) do
    alerts =
      Enum.map(Alerts.list_alerts(), fn alert ->
        Map.put(alert, :pending, Alerts.count_pending_matches(alert))
      end)

    socket
    |> assign(:alerts, alerts)
    |> assign(:mail_configured, Alerts.configured?())
    |> assign(:alert_recipient, Alerts.alert_recipient())
  end

  defp criteria_summary(criteria) when is_map(criteria) and map_size(criteria) > 0 do
    criteria
    |> Enum.sort_by(fn {key, _value} -> key end)
    |> Enum.map(fn {key, value} ->
      "#{String.replace(key, "_", " ")}: #{value |> List.wrap() |> Enum.join(", ")}"
    end)
    |> Enum.join("; ")
  end

  defp criteria_summary(_), do: "everything"

  defp format_alert_time(nil), do: "—"

  defp format_alert_time(%DateTime{} = datetime) do
    Calendar.strftime(datetime, "%Y-%m-%d %H:%M")
  end

  defp changeset_message(changeset) do
    changeset
    |> Ecto.Changeset.traverse_errors(fn {msg, opts} ->
      Enum.reduce(opts, msg, fn {key, value}, acc ->
        String.replace(acc, "%{#{key}}", to_string(value))
      end)
    end)
    |> Enum.map(fn {field, messages} -> "#{field} #{Enum.join(messages, ", ")}" end)
    |> Enum.join("; ")
  end

  defp load_admin_properties(socket) do
    search = socket.assigns[:prop_search] || ""
    page = socket.assigns[:prop_page] || 1

    opts = [
      search: search,
      include_inactive: true,
      sort_by: "inserted_at",
      sort_direction: "desc",
      limit: @prop_page_size,
      offset: (page - 1) * @prop_page_size
    ]

    total = RealEstate.count_properties(search: search, include_inactive: true)

    socket
    |> assign(:admin_properties, RealEstate.list_properties(opts))
    |> assign(:prop_total, total)
    |> assign(:prop_pages, ceil(total / @prop_page_size))
  end

  defp get_job_status do
    %{
      last_scrape:
        last_completed_job([
          "Rzeczywiscie.Workers.OlxScraperWorker",
          "Rzeczywiscie.Workers.OtodomScraperWorker"
        ]),
      last_geocode: last_completed_job(["Rzeczywiscie.Workers.GeocodingWorker"]),
      last_llm: last_completed_job(["Rzeczywiscie.Workers.LLMAnalysisWorker"])
    }
  end

  defp last_completed_job(workers) do
    Repo.one(
      from(j in "oban_jobs",
        where: j.worker in ^workers and j.state == "completed",
        order_by: [desc: j.completed_at],
        limit: 1,
        select: j.completed_at
      )
    )
    |> case do
      # schemaless select returns a naive timestamp
      %NaiveDateTime{} = naive -> DateTime.from_naive!(naive, "Etc/UTC")
      other -> other
    end
  end

  # ── Job queue helpers ────────────────────────────────

  defp get_queue_snapshot do
    executing =
      Repo.all(
        from(j in "oban_jobs",
          where: j.state == "executing",
          order_by: [asc: j.attempted_at],
          limit: 20,
          select: %{
            worker: j.worker,
            queue: j.queue,
            args: j.args,
            meta: j.meta,
            attempt: j.attempt,
            max_attempts: j.max_attempts,
            attempted_at: j.attempted_at,
            errors: j.errors
          }
        )
      )
      # running_for is part of the assign on purpose: durations rendered from
      # the wall clock freeze, because an unchanged job row means an unchanged
      # assign and LiveView skips the re-render
      |> Enum.map(fn j ->
        j
        |> Map.put(:running_for, format_duration(j.attempted_at))
        |> Map.put(:retry_error, if(j.attempt > 1, do: last_error(j.errors)))
      end)

    counts =
      Repo.all(from(j in "oban_jobs", group_by: j.state, select: {j.state, count(j.id)}))
      |> Map.new()

    finished =
      Repo.all(
        from(j in "oban_jobs",
          where: j.state in ["completed", "discarded", "cancelled"],
          order_by: [desc: j.attempted_at],
          limit: 5,
          select: %{
            worker: j.worker,
            state: j.state,
            args: j.args,
            meta: j.meta,
            errors: j.errors,
            attempted_at: j.attempted_at,
            finished_at: fragment("coalesce(?, ?, ?)", j.completed_at, j.discarded_at, j.cancelled_at)
          }
        )
      )
      |> Enum.map(fn j ->
        j
        |> Map.put(:took, format_took(j.attempted_at, j.finished_at))
        |> Map.put(:ago, format_ago(j.finished_at))
        |> Map.put(:fail_error, if(j.state != "completed", do: last_error(j.errors)))
      end)

    retryable =
      Repo.all(
        from(j in "oban_jobs",
          where: j.state == "retryable",
          order_by: [asc: j.scheduled_at],
          limit: 10,
          select: %{
            worker: j.worker,
            args: j.args,
            attempt: j.attempt,
            max_attempts: j.max_attempts,
            errors: j.errors,
            scheduled_at: j.scheduled_at
          }
        )
      )
      |> Enum.map(fn j ->
        j
        |> Map.put(:last_error, last_error(j.errors))
        |> Map.put(:retry_in, format_in(j.scheduled_at))
      end)

    %{executing: executing, counts: counts, finished: finished, retryable: retryable}
  end

  # Oban stores one entry per failed attempt; the first line of the newest
  # one is the human-readable exception, the rest is stacktrace.
  defp last_error(errors) when is_list(errors) and errors != [] do
    errors
    |> List.last()
    |> Map.get("error", "")
    |> String.split("\n")
    |> hd()
    |> String.slice(0, 200)
  end

  defp last_error(_), do: nil

  defp format_in(%NaiveDateTime{} = naive) do
    secs = NaiveDateTime.diff(naive, NaiveDateTime.utc_now())
    if secs <= 0, do: "any moment", else: "in #{format_secs(secs)}"
  end

  defp format_in(_), do: nil
  

  defp format_took(%NaiveDateTime{} = from, %NaiveDateTime{} = to),
    do: format_secs(NaiveDateTime.diff(to, from))

  defp format_took(_, _), do: nil

  defp format_ago(%NaiveDateTime{} = naive) do
    secs = max(NaiveDateTime.diff(NaiveDateTime.utc_now(), naive), 0)
    "#{format_secs(secs)} ago"
  end

  defp format_ago(_), do: nil

  defp format_secs(secs) when secs < 60, do: "#{secs}s"
  defp format_secs(secs) when secs < 3600, do: "#{div(secs, 60)}m #{rem(secs, 60)}s"
  defp format_secs(secs), do: "#{div(secs, 3600)}h #{div(rem(secs, 3600), 60)}m"
  

  defp queue_count(queue, state), do: Map.get(queue.counts, state, 0)

  defp get_cron_schedule do
    plugins = Application.get_env(:rzeczywiscie, Oban, [])[:plugins] || []

    with {_, cron_opts} <- List.keyfind(plugins, Oban.Plugins.Cron, 0) do
      (cron_opts[:crontab] || [])
      |> Enum.map(fn
        {expr, worker} -> {expr, worker, %{}}
        {expr, worker, opts} -> {expr, worker, Map.new(opts[:args] || %{})}
      end)
      |> Enum.map(fn {expr, worker, args} ->
        next_at = expr |> Oban.Cron.Expression.parse!() |> Oban.Cron.Expression.next_at("Etc/UTC")
        %{worker: short_worker(inspect(worker)), args: args, next_at: next_at, eta: format_eta(next_at)}
      end)
      |> Enum.sort_by(& &1.next_at, DateTime)
    else
      _ -> []
    end
  end

  defp short_worker(worker) do
    worker
    |> String.replace_prefix("Rzeczywiscie.Workers.", "")
    |> String.replace_suffix("Worker", "")
  end

  defp format_args(args) do
    args
    |> Enum.map_join(" ", fn {k, v} -> "#{k}=#{v}" end)
  end

  # running-for duration from a (naive) attempted_at timestamp
  defp format_duration(%NaiveDateTime{} = naive),
    do: format_duration(DateTime.from_naive!(naive, "Etc/UTC"))

  defp format_duration(%DateTime{} = dt) do
    secs = DateTime.diff(DateTime.utc_now(), dt)

    cond do
      secs < 60 -> "#{secs}s"
      secs < 3600 -> "#{div(secs, 60)}m #{rem(secs, 60)}s"
      true -> "#{div(secs, 3600)}h #{div(rem(secs, 3600), 60)}m"
    end
  end

  defp format_duration(_), do: "—"

  defp price_cell(%{price: nil}), do: "—"
  defp price_cell(%{currency: c} = p) when c in [nil, "PLN"], do: zloty(p.price)
  defp price_cell(p), do: "#{group(p.price)} #{p.currency}"

  # "in 23m" / "in 3h 05m" until a future timestamp
  defp format_eta(%DateTime{} = dt) do
    secs = max(DateTime.diff(dt, DateTime.utc_now()), 0)

    cond do
      secs < 60 -> "in <1m"
      secs < 3600 -> "in #{div(secs, 60)}m"
      true -> "in #{div(secs, 3600)}h #{String.pad_leading(to_string(div(rem(secs, 3600), 60)), 2, "0")}m"
    end
  end

  defp format_eta(_), do: "—"
end
