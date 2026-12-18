<script>
  import { onDestroy, tick } from 'svelte'
  import { group, plural, TYPES } from '../js/listing.js'

  export let filters = {}
  export let sort
  export let view = 'table'
  export let voivodeships = []
  export let total = 0
  export let changeFilters
  export let changeSort
  export let changeView

  const VIEWS = [['table', 'Table'], ['cards', 'Cards'], ['map', 'Map']]
  const OFFERS = [['sprzedaż', 'Sale'], ['wynajem', 'Rent']]
  const SOURCES = [['olx', 'OLX'], ['otodom', 'Otodom']]
  const ROOMS = [[1, '1'], [2, '2'], [3, '3'], [4, '4'], [5, '5+']]
  // The table sorts from its headings, which phones don't have
  const SORTS = [
    ['inserted_at', 'desc', 'Newest'], ['price_vs_median', 'asc', 'Best value'],
    ['price', 'asc', 'Lowest price'], ['price_per_sqm', 'asc', 'Lowest zł/m²']
  ]
  const NUMBERS = ['min_price', 'max_price', 'min_area', 'max_area']

  $: regions = voivodeships.map(v => [v.value, v.label])

  const labelOf = (options, value) => (options.find(([v]) => v === value) || [null, value])[1]

  function range(min, max, unit) {
    if (min != null && max != null) return `${group(min)}–${group(max)} ${unit}`
    if (min != null) return `From ${group(min)} ${unit}`
    if (max != null) return `To ${group(max)} ${unit}`
    return null
  }

  // Each chip: the filter keys it clears, and its text
  $: chips = [
    [['transaction_type'], filters.transaction_type && labelOf(OFFERS, filters.transaction_type)],
    [['property_type'], filters.property_type && labelOf(TYPES, filters.property_type)],
    [['voivodeship'], filters.voivodeship && labelOf(regions, filters.voivodeship)],
    [['city'], filters.city],
    [['min_price', 'max_price'], range(filters.min_price, filters.max_price, 'zł')],
    [['min_area', 'max_area'], range(filters.min_area, filters.max_area, 'm²')],
    [['rooms'], filters.rooms && (filters.rooms === 5 ? '5+ rooms' : plural(filters.rooms, 'room'))],
    [['source'], filters.source && labelOf(SOURCES, filters.source)],
    [['search'], filters.search && `“${filters.search}”`]
  ].filter(([, label]) => label)

  let timer
  onDestroy(() => clearTimeout(timer))

  // What is typed but not sent yet; a click on another filter sends it along
  let typed = {}

  function set(changes) {
    clearTimeout(timer)
    const next = { ...filters, ...typed, ...changes }
    typed = {}
    for (const key of Object.keys(next)) {
      if (next[key] === '' || next[key] == null) delete next[key]
    }
    changeFilters(next)
  }

  function type(key, raw) {
    const text = raw.trim()
    const number = parseFloat(text)
    typed = { ...typed, [key]: NUMBERS.includes(key) ? (Number.isNaN(number) ? '' : number) : text }
    clearTimeout(timer)
    timer = setTimeout(() => set({}), 400)
  }

  const clearKeys = keys => set(Object.fromEntries(keys.map(k => [k, ''])))

  let chipList
  let filterButton

  // The pressed chip goes away, so the keyboard moves on to the one after it
  async function removeChip(index, keys) {
    clearKeys(keys)
    await tick()
    const left = chipList.querySelectorAll('button')
    ;(left[index] ?? left[left.length - 1] ?? filterButton).focus()
  }

  function clearAll() {
    clearTimeout(timer)
    typed = {}
    changeFilters({})
  }
</script>

{#snippet options(legend, key, list, any)}
  <fieldset>
    <legend class="k-legend">{legend}</legend>
    {#each [['', any], ...list] as [value, label] (value)}
      <label class="k-opt">
        <input type="radio" name={key} checked={(filters[key] ?? '') === value} onchange={() => set({ [key]: value })} />
        {label}
      </label>
    {/each}
  </fieldset>
{/snippet}

{#snippet field(label, key, placeholder)}
  <label class="k-field">
    {label}
    <input
      type={NUMBERS.includes(key) ? 'number' : 'text'}
      inputmode={NUMBERS.includes(key) ? 'numeric' : undefined}
      min={NUMBERS.includes(key) ? 0 : undefined}
      name={key}
      {placeholder}
      autocomplete="off"
      value={typed[key] ?? filters[key] ?? ''}
      oninput={e => type(key, e.currentTarget.value)}
      onkeydown={e => {
        if (e.key === 'Enter') {
          set({})
          e.currentTarget.closest('[popover]').hidePopover()
        }
      }}
    />
  </label>
{/snippet}

<section class="k-bar" aria-label="Filters and view">
  <p class="k-count" aria-live="polite"><b>{group(total)}</b> {total === 1 ? 'listing' : 'listings'}</p>

  <div class="k-tools">
    <button type="button" class="k-filter" popovertarget="property-filters" bind:this={filterButton}>
      Filters{#if chips.length}<i>{chips.length}</i>{/if}
      <span class="hero-chevron-down-mini k-chev size-5"></span>
    </button>
    <div class="k-chips" bind:this={chipList}>
      {#each chips as [keys, label], i (keys[0])}
        <button type="button" aria-label={`Remove filter: ${label}`} onclick={() => removeChip(i, keys)}>
          {label}<span class="hero-x-mark-mini size-4"></span>
        </button>
      {/each}
    </div>
  </div>

  <div class="k-switch" role="group" aria-label="View">
    {#each VIEWS as [value, label] (value)}
      <button type="button" aria-pressed={view === value} onclick={() => changeView(value)}>{label}</button>
    {/each}
  </div>

  <div class="k-panel" id="property-filters" popover="auto" role="dialog" aria-label="Filters">
    <div class="k-fields">
      <div class="k-two is-wide">
        {@render field('Words in the listing', 'search', 'balkon, garaż')}
        {@render field('City', 'city', 'Kraków')}
      </div>
      <div class="k-two">
        {@render options('Offer', 'transaction_type', OFFERS, 'Both')}
        {@render options('Source', 'source', SOURCES, 'Both')}
      </div>
      {@render options('Type', 'property_type', TYPES, 'All')}
      {#if regions.length > 1}
        {@render options('Region', 'voivodeship', regions, 'All')}
      {/if}
      {@render options('Rooms', 'rooms', ROOMS, 'Any')}
      <div class="k-two is-wide">
        <div role="group" aria-label="Price, zł">
          <span class="k-legend">Price, zł</span>
          <div class="k-range">
            {@render field('From', 'min_price', 'Any')}
            {@render field('To', 'max_price', 'Any')}
          </div>
        </div>
        <div role="group" aria-label="Area, m²">
          <span class="k-legend">Area, m²</span>
          <div class="k-range">
            {@render field('From', 'min_area', 'Any')}
            {@render field('To', 'max_area', 'Any')}
          </div>
        </div>
      </div>
      <fieldset class="is-wide {view === 'table' ? 'k-phone' : ''}">
        <legend class="k-legend">Sort by</legend>
        <div class="k-row">
          {#each SORTS as [column, direction, label] (column)}
            <label class="k-opt">
              <input type="radio" name="sort" checked={sort.column === column} onchange={() => changeSort({ column, direction })} />
              {label}
            </label>
          {/each}
        </div>
      </fieldset>
    </div>
    <div class="k-done">
      <button type="button" class="k-go" popovertarget="property-filters" popovertargetaction="hide">
        {total ? `Show ${group(total)} ${total === 1 ? 'listing' : 'listings'}` : 'No listings match'}
      </button>
      <button type="button" class="k-clear" onclick={clearAll}>Clear all</button>
    </div>
  </div>
</section>
