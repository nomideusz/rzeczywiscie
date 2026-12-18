<script>
  import FilterBar from './FilterBar.svelte'
  import PropertyTable from './PropertyTable.svelte'
  import PropertyCards from './PropertyCards.svelte'
  import PropertyMap from './PropertyMap.svelte'
  import { onMount, tick } from 'svelte'

  export let properties = []
  export let map_properties = []
  export let pagination = { page: 1, page_size: 50, total_count: 0, total_pages: 1 }
  export let voivodeships = [] // [{value, label, slug, center}] - regions we cover
  export let map_center = null // fallback map center for the selected region
  export let live

  const SEEN_KEY = 'kruk:seen'
  const SEEN_LIMIT = 2000

  let view = 'table' // 'table', 'cards' or 'map'
  let filters = {}
  let sort = { column: 'inserted_at', direction: 'desc' }
  let selectedPropertyId = null // listing to open on the map
  let busy = false
  let seen = new Set() // listings opened in this browser

  // New data from the server ends the wait
  $: properties, (busy = false)

  onMount(() => {
    try {
      seen = new Set(JSON.parse(localStorage.getItem(SEEN_KEY) || '[]'))
    } catch {
      seen = new Set()
    }

    if (live && live.handleEvent) {
      live.handleEvent('favorite-updated', ({ property_id, is_favorited }) => {
        const update = p => (p.id === property_id ? { ...p, is_favorited } : p)
        properties = properties.map(update)
        map_properties = map_properties.map(update)
      })
    }
  })

  function push(event, payload) {
    busy = true
    live.pushEvent(event, payload)
  }

  function changeFilters(next) {
    filters = next
    push('filters_changed', next)
  }

  function changeSort(next) {
    sort = next
    push('sort_changed', next)
  }

  function changePage(page) {
    push('page_changed', { page })
    window.scrollTo({ top: 0 })
  }

  function changeView(next) {
    view = next
    if (next !== 'map') selectedPropertyId = null
    // The map data is only loaded once someone opens the map
    live.pushEvent('view_changed', { view: next })
  }

  // Some buttons disappear once pressed; keep the keyboard somewhere useful
  async function focusOn(selector) {
    await tick()
    document.querySelector(selector)?.focus({ preventScroll: true })
  }

  function showOnMap(id) {
    changeView('map')
    selectedPropertyId = id
    window.scrollTo({ top: 0 })
    focusOn('.k-switch [aria-pressed="true"]')
  }

  function clearFilters() {
    changeFilters({})
    focusOn('.k-filter')
  }

  function toggleFavorite(id) {
    live.pushEvent('toggle_favorite', { property_id: id })
  }

  function markSeen(id) {
    seen = new Set([...seen, id])
    try {
      localStorage.setItem(SEEN_KEY, JSON.stringify([...seen].slice(-SEEN_LIMIT)))
    } catch {
      // Private windows can refuse storage; the row still dims until reload
    }
  }

  $: rowProps = { properties, filters, seen, showOnMap, toggleFavorite, markSeen }
  $: lastPage = Math.max(pagination.total_pages, 1)
</script>

<h1 class="sr-only">Properties</h1>

<FilterBar
  {filters}
  {sort}
  {view}
  {voivodeships}
  total={pagination.total_count}
  {changeFilters}
  {changeSort}
  {changeView}
/>

<div class="k-page">
  {#if view === 'map'}
    <PropertyMap properties={map_properties} {live} {selectedPropertyId} defaultCenter={map_center} />
  {:else}
    <div class={busy ? 'k-busy' : ''} aria-busy={busy}>
      {#if properties.length === 0 && pagination.total_count === 0}
        <p class="k-empty">
          {#if Object.keys(filters).length}
            No listings match these filters.
            <button type="button" class="k-link" onclick={clearFilters}>Clear all filters</button>
          {:else}
            No listings yet. They appear here after the first scrape.
          {/if}
        </p>
      {:else if view === 'table'}
        <PropertyTable {...rowProps} {sort} {changeSort} />
      {:else}
        <PropertyCards {...rowProps} {sort} />
      {/if}
    </div>

    {#if lastPage > 1}
      <nav class="k-pages" aria-label="Pages">
        {#if pagination.page > 2}
          <button type="button" class="k-btn" onclick={() => changePage(1)}>First</button>
        {/if}
        <button type="button" class="k-btn" disabled={pagination.page <= 1} onclick={() => changePage(pagination.page - 1)}>Previous</button>
        <p>Page {pagination.page} of {lastPage}</p>
        <button type="button" class="k-btn" disabled={pagination.page >= lastPage} onclick={() => changePage(pagination.page + 1)}>Next</button>
        {#if pagination.page < lastPage - 1}
          <button type="button" class="k-btn" onclick={() => changePage(lastPage)}>Last</button>
        {/if}
      </nav>
    {/if}
  {/if}
</div>
