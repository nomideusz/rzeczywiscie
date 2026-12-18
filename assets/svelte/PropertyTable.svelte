<script>
  import { group, pricePerSqm, weight, signed, medianNote, age, isNew, place, address, sourceName, aiSummary, aiVerdict } from '../js/listing.js'

  export let properties = []
  export let filters = {}
  export let seen = new Set()
  export let sort = { column: 'inserted_at', direction: 'desc' }
  export let changeSort
  export let showOnMap
  export let toggleFavorite
  export let markSeen

  // column, heading, class, first click direction
  const COLUMNS = [
    ['price_vs_median', 'vs median', 'c-pct', 'asc'],
    ['price_per_sqm', 'zł/m²', 'c-big is-num', 'asc'],
    [null, '', 'c-gap'],
    ['title', 'Property', 'c-name', 'asc'],
    ['price', 'Price, zł', 'c-price is-num', 'asc'],
    ['area_sqm', 'm²', 'c-area is-num', 'desc'],
    ['aqi', 'AQI', 'c-aqi is-num', 'asc'],
    ['inserted_at', 'Age', 'c-age is-num', 'desc'],
    ['source', 'Source', 'c-src', 'asc'],
    [null, 'Favorite', 'c-star']
  ]

  function sortBy(column, first) {
    const flip = sort.column === column
    const direction = flip ? (sort.direction === 'asc' ? 'desc' : 'asc') : first
    changeSort({ column, direction })
  }

  // Newest first means the smallest age first, so "Age" reads the other way round
  function rising(column) {
    return (sort.direction === 'asc') !== (column === 'inserted_at')
  }

  const ariaSort = (column, current) =>
    current.column !== column ? 'none' : rising(column) ? 'ascending' : 'descending'

  // Full title, photo and summary next to the pointer or the focused title
  const PREVIEW = { width: 320, height: 400, gap: 24 }
  let preview = null
  let at = { x: 0, y: 0 }
  let broken = new Set()

  function placePreview(x, y) {
    const right = x + PREVIEW.gap
    at = {
      x: right + PREVIEW.width > window.innerWidth ? Math.max(12, x - PREVIEW.width - PREVIEW.gap) : right,
      y: Math.max(12, Math.min(y - 120, window.innerHeight - PREVIEW.height - 12))
    }
  }

  const movePreview = e => placePreview(e.clientX, e.clientY)
  const closePreview = () => (preview = null)

  function openPreview(title, p, x, y) {
    if (!window.matchMedia('(hover: hover)').matches) return
    const photo = p.image_url && !broken.has(p.image_url)
    const cut = title.scrollWidth > title.clientWidth
    if (!photo && !cut && !aiSummary(p) && !p.description) return
    preview = p
    placePreview(x, y)
  }

  // Keyboard users get it too; a click also focuses, but has the pointer version
  function focusPreview(e, p) {
    if (!e.currentTarget.matches(':focus-visible')) return
    const { right, top } = e.currentTarget.getBoundingClientRect()
    openPreview(e.currentTarget, p, right, top)
  }

  const excerpt = text => (text.length > 170 ? text.slice(0, 170).trimEnd() + '…' : text)
</script>

<svelte:window onkeydown={e => e.key === 'Escape' && closePreview()} />

<table class="k-table">
  <thead>
    <tr>
      {#each COLUMNS as [column, label, cls, first]}
        {#if column}
          <th class={cls} scope="col" aria-sort={ariaSort(column, sort)}>
            <button type="button" onclick={() => sortBy(column, first)}>
              {label}{#if sort.column === column}<span class="{rising(column) ? 'hero-arrow-up-mini' : 'hero-arrow-down-mini'} size-3.5"></span>{/if}
            </button>
          </th>
        {:else}
          <th class={cls} scope="col">{#if label}<span class="sr-only">{label}</span>{/if}</th>
        {/if}
      {/each}
    </tr>
  </thead>
  <tbody>
    {#each properties as p (p.id)}
      {@const pct = p.price_vs_median}
      {@const sqm = pricePerSqm(p)}
      <tr class={seen.has(p.id) ? 'k-seen' : ''} style="--w:{weight(pct).toFixed(2)}">
        <td class="c-pct k-pct {pct <= -10 ? 'is-good' : ''}" title={medianNote(p)}>{pct == null ? '' : signed(pct)}</td>
        <td class="c-big k-big is-num">{#if sqm}{group(sqm)}<span class="sr-only"> zł/m²</span>{:else}—{/if}</td>
        <td class="c-gap"></td>
        <td class="c-name">
          <div class="k-name">
            <a
              class="k-title"
              href={p.url}
              target="_blank"
              rel="noopener"
              onclick={() => markSeen(p.id)}
              onauxclick={() => markSeen(p.id)}
              onmouseenter={e => openPreview(e.currentTarget, p, e.clientX, e.clientY)}
              onmousemove={movePreview}
              onmouseleave={closePreview}
              onfocus={e => focusPreview(e, p)}
              onblur={closePreview}
            >{p.title}</a>
            {#if sort.column !== 'inserted_at' && isNew(p.inserted_at)}<span class="k-tag">New</span>{/if}
            {#if p.transaction_type === 'wynajem' && !filters.transaction_type}<span class="k-tag is-soft">Rent</span>{/if}
            {#if p.latitude && p.longitude}
              <button type="button" class="k-place" title="{address(p)}. Show on map" onclick={() => showOnMap(p.id)}>{place(p)}</button>
            {:else}
              <span class="k-place" title={address(p)}>{place(p)}</span>
            {/if}
            {#if seen.has(p.id)}<span class="sr-only">, already opened</span>{/if}
          </div>
        </td>
        <td class="c-price k-price is-num">
          {#if p.price_drop}<span class="k-drop" title="Price dropped by {group(p.price_drop)} zł in the last 14 days"><span class="hero-arrow-down-mini size-4"></span>{group(p.price_drop)}</span>{/if}{#if p.price}{group(p.price)}<span class="k-only-phone">&nbsp;zł</span>{:else}<span class="is-mid">not given</span>{/if}
        </td>
        <td class="c-area is-num is-mid">{#if p.area_sqm}{group(p.area_sqm)}<span class="k-only-phone">&nbsp;m²</span>{:else}—{/if}</td>
        <td class="c-aqi is-num is-mid" title={p.aqi_category}>{p.aqi ?? '—'}</td>
        <td class="c-age is-num is-mid">{age(p.inserted_at)}</td>
        <td class="c-src is-mid">
          <a class="k-out" href={p.url} target="_blank" rel="noopener" aria-label="Open on {sourceName(p.source)}" onclick={() => markSeen(p.id)}>
            {sourceName(p.source)}<span class="hero-arrow-up-right-mini size-4"></span>
          </a>
        </td>
        <td class="c-star is-num">
          <button type="button" class="k-star" aria-pressed={p.is_favorited} aria-label="Favorite: {p.title}" onclick={() => toggleFavorite(p.id)}>
            <span class="{p.is_favorited ? 'hero-star-solid' : 'hero-star'} size-5"></span>
          </button>
        </td>
      </tr>
    {/each}
  </tbody>
</table>

{#if preview}
  <div class="k-preview" style="left:{at.x}px;top:{at.y}px" aria-hidden="true">
    {#if preview.image_url && !broken.has(preview.image_url)}
      <img src={preview.image_url} alt="" onerror={() => { broken = new Set([...broken, preview.image_url]) }} />
    {/if}
    <p class="font-semibold">{preview.title}</p>
    {#if aiVerdict(preview) || aiSummary(preview) || preview.description}
      <p class="!pt-1.5 text-mid">
        {#if aiVerdict(preview)}<span class="font-medium text-ink">{aiVerdict(preview)}.</span>{/if}
        {excerpt(aiSummary(preview) || preview.description || '')}
      </p>
    {/if}
  </div>
{/if}
