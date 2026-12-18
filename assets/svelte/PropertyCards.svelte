<script>
  import { group, plural, pricePerSqm, weight, signed, medianNote, age, isNew, place, address, sourceName, aiSummary, aiVerdict, typeName } from '../js/listing.js'

  export let properties = []
  export let filters = {}
  export let seen = new Set()
  export let sort = { column: 'inserted_at', direction: 'desc' }
  export let showOnMap
  export let toggleFavorite
  export let markSeen

  let broken = new Set()

  // "54 m², 3 rooms, Apartment, AQI 42"
  const facts = p =>
    [p.area_sqm && `${group(p.area_sqm)} m²`, p.rooms && plural(p.rooms, 'room'), typeName(p.property_type), p.aqi && `AQI ${p.aqi}`]
      .filter(Boolean)
      .join(', ')
</script>

<ul class="k-cards">
  {#each properties as p (p.id)}
    {@const pct = p.price_vs_median}
    {@const sqm = pricePerSqm(p)}
    <li class="k-card {seen.has(p.id) ? 'k-seen' : ''}" style="--w:{weight(pct).toFixed(2)}">
      <a class="k-photo" href={p.url} target="_blank" rel="noopener" tabindex="-1" aria-hidden="true" onclick={() => markSeen(p.id)}>
        {#if p.image_url && !broken.has(p.image_url)}
          <img src={p.image_url} alt="" loading="lazy" onerror={() => { broken = new Set([...broken, p.image_url]) }} />
        {:else}
          No photo
        {/if}
      </a>

      <div class="mt-4 flex items-end justify-between gap-3">
        <p class="flex items-baseline gap-2.5">
          <span class="k-big">{sqm ? group(sqm) : '—'}</span>
          {#if sqm}<span class="text-mid">zł/m²</span>{:else}<span class="sr-only">Price per m² not known</span>{/if}
          {#if pct != null}<span class="k-pct {pct <= -10 ? 'is-good' : ''}" title={medianNote(p)}>{signed(pct)}</span>{/if}
        </p>
        <button type="button" class="k-star -mb-2" aria-pressed={p.is_favorited} aria-label="Favorite: {p.title}" onclick={() => toggleFavorite(p.id)}>
          <span class="{p.is_favorited ? 'hero-star-solid' : 'hero-star'} size-5"></span>
        </button>
      </div>

      <div class="mt-3 flex items-start justify-between gap-2">
        <a class="k-title" href={p.url} target="_blank" rel="noopener" title={p.title} onclick={() => markSeen(p.id)}>{p.title}</a>
        {#if sort.column !== 'inserted_at' && isNew(p.inserted_at)}<span class="k-tag mt-1.5">New</span>{/if}
      </div>
      {#if p.latitude && p.longitude}
        <button type="button" class="k-place !ml-0 !max-w-full text-left" title="Show on map" onclick={() => showOnMap(p.id)}>{address(p)}</button>
      {:else}
        <p class="text-mid">{address(p)}</p>
      {/if}

      <p class="mt-2">
        <span class="k-price">{p.price ? `${group(p.price)} zł` : 'Price not given'}</span>
        {#if p.transaction_type === 'wynajem' && !filters.transaction_type}<span class="k-tag is-soft inline-block">Rent</span>{/if}
        {#if p.price_drop}<span class="k-drop !mr-0 ml-1"><span class="hero-arrow-down-mini size-4"></span>{group(p.price_drop)}</span>{/if}
      </p>
      {#if facts(p)}<p class="text-mid">{facts(p)}</p>{/if}

      {#if aiSummary(p)}
        <p class="k-why">{#if aiVerdict(p)}<b>{aiVerdict(p)}.</b>{/if} {aiSummary(p)}</p>
      {/if}
      {#if p.description && p.description.length > 50}
        <details class="k-more">
          <summary>Description</summary>
          <div class="is-text">{p.description.slice(0, 800)}{p.description.length > 800 ? '…' : ''}</div>
        </details>
      {/if}

      <p class="mt-2 flex justify-between text-mid">
        <a class="k-out" href={p.url} target="_blank" rel="noopener" aria-label="Open on {sourceName(p.source)}" onclick={() => markSeen(p.id)}>
          {sourceName(p.source)}<span class="hero-arrow-up-right-mini size-4"></span>
        </a>
        <span>{age(p.inserted_at)}</span>
      </p>
    </li>
  {/each}
</ul>
