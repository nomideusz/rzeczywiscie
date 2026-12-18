<script>
  import { onMount, onDestroy } from 'svelte'
  import { group, plural, pricePerSqm, signed, address, sourceName } from '../js/listing.js'

  export let properties = []
  export let selectedPropertyId = null
  export let defaultCenter = null // region center, used until markers set the bounds

  // Kraków, Małopolskie - only used while there are no markers to fit bounds to
  const FALLBACK_CENTER = { lat: 50.0647, lng: 19.9450 }
  const DEFAULT_ZOOM = 11

  // The darker the dot, the worse the air
  const AIR = [
    { upTo: 50, label: 'Good, 0–50', fill: '#ffffff' },
    { upTo: 100, label: 'Moderate, 51–100', fill: '#b9bdc5' },
    { upTo: 150, label: 'Bad for sensitive people, 101–150', fill: '#767c88' },
    { upTo: Infinity, label: 'Unhealthy, over 150', fill: '#0d0f14' }
  ]
  const NO_AIR = { label: 'No air data', fill: '#ffffff', faint: true }
  const airOf = aqi => (aqi ? AIR.find(a => aqi <= a.upTo) : NO_AIR)

  // Grey map, so the listings are the darkest thing on it
  const MAP_STYLE = [
    { stylers: [{ saturation: -100 }] },
    { featureType: 'poi', stylers: [{ visibility: 'off' }] },
    { featureType: 'transit', stylers: [{ visibility: 'simplified' }, { lightness: 30 }] }
  ]

  let mapContainer
  let google
  let map
  let mapLoaded = false
  let loadError = null
  let infoWindow = null
  let markers = []
  let markersByPropertyId = {}
  let markerCluster = null
  let airLayer = null
  let showAir = false

  $: located = properties.filter(p => p.latitude && p.longitude)

  function apiKey() {
    const meta = document.querySelector('meta[name="google-maps-api-key"]')
    return meta ? meta.getAttribute('content') : ''
  }

  function loadScript(src) {
    return new Promise((resolve, reject) => {
      const script = document.createElement('script')
      script.src = src
      script.async = true
      script.onload = resolve
      script.onerror = () => reject(new Error(`Could not load ${new URL(src).host}`))
      document.head.appendChild(script)
    })
  }

  onMount(async () => {
    try {
      if (!window.google?.maps) {
        const key = apiKey()
        if (!key) {
          loadError = 'The Google Maps key is missing. Set GOOGLE_MAPS_API_KEY on the server.'
          return
        }
        await loadScript(`https://maps.googleapis.com/maps/api/js?key=${key}&libraries=marker`)
      }
      if (!window.markerClusterer) {
        // Without clustering the map still works, with every marker drawn
        await loadScript('https://unpkg.com/@googlemaps/markerclusterer/dist/index.min.js').catch(() => {})
      }
      if (!mapContainer) return

      google = window.google
      map = new google.maps.Map(mapContainer, {
        center: defaultCenter || FALLBACK_CENTER,
        zoom: DEFAULT_ZOOM,
        styles: MAP_STYLE,
        streetViewControl: false,
        mapTypeControl: false
      })
      infoWindow = new google.maps.InfoWindow()
      mapLoaded = true
    } catch (error) {
      loadError = `${error.message || 'The map did not load'}. Check the connection and reload the page.`
    }
  })

  // Google's air quality tiles, drawn over the map on request
  function makeAirLayer() {
    return new google.maps.ImageMapType({
      getTileUrl: (coord, zoom) =>
        `https://airquality.googleapis.com/v1/mapTypes/US_AQI/heatmapTiles/${zoom}/${coord.x}/${coord.y}?key=${apiKey()}`,
      tileSize: new google.maps.Size(256, 256),
      name: 'Air quality',
      opacity: 0.4,
      minZoom: 0,
      maxZoom: 16
    })
  }

  $: if (mapLoaded) {
    const at = airLayer ? map.overlayMapTypes.getArray().indexOf(airLayer) : -1
    if (showAir && at === -1) {
      airLayer = airLayer || makeAirLayer()
      map.overlayMapTypes.push(airLayer)
    } else if (!showAir && at !== -1) {
      map.overlayMapTypes.removeAt(at)
    }
  }

  // Built from nodes, not an HTML string: titles come from scraped ads
  function infoContent(p) {
    const el = (tag, style, text) => {
      const node = document.createElement(tag)
      node.style.cssText = style
      if (text) node.textContent = text
      return node
    }
    const box = el('div', 'width:280px;font:400 15px/1.4 "Inter Tight",sans-serif;color:#0d0f14')
    if (p.image_url) {
      const img = el('img', 'display:block;width:100%;height:180px;object-fit:cover;border-radius:3px;margin-bottom:12px')
      img.src = p.image_url
      img.alt = ''
      img.onerror = () => img.remove()
      box.append(img)
    }
    const sqm = pricePerSqm(p)
    if (sqm) {
      const median = p.price_vs_median != null ? `  ${signed(p.price_vs_median)} vs median` : ''
      const line = el('div', 'display:flex;align-items:baseline;gap:8px;margin-bottom:6px')
      line.append(el('span', 'font-size:32px;line-height:1;font-weight:700;letter-spacing:-.025em', group(sqm)))
      line.append(el('span', 'color:#5b606b', `zł/m²${median}`))
      box.append(line)
    }
    box.append(el('div', 'font-size:16px;font-weight:600;line-height:1.3', p.title || 'Untitled listing'))
    box.append(el('div', 'color:#5b606b', address(p)))
    const facts = [
      p.price ? `${group(p.price)} zł` : 'Price not given',
      p.area_sqm && `${group(p.area_sqm)} m²`,
      p.rooms && plural(p.rooms, 'room'),
      p.aqi && `AQI ${p.aqi}`
    ]
    box.append(el('div', 'margin-top:6px', facts.filter(Boolean).join(', ')))
    const link = el('a', 'display:inline-block;margin-top:10px;font-weight:600;color:#0d0f14;text-decoration:underline', `Open on ${sourceName(p.source)}`)
    link.href = p.url
    link.target = '_blank'
    link.rel = 'noopener noreferrer'
    box.append(link)
    return box
  }

  function openInfo(p, marker) {
    infoWindow.setContent(infoContent(p))
    infoWindow.open(map, marker)
  }

  function clearMarkers() {
    if (markerCluster) markerCluster.clearMarkers()
    markerCluster = null
    markers.forEach(marker => marker.setMap(null))
    markers = []
    markersByPropertyId = {}
  }

  const dot = (fill, scale, stroke, weight) => ({
    path: google.maps.SymbolPath.CIRCLE,
    scale,
    fillColor: fill,
    fillOpacity: 1,
    strokeColor: stroke,
    strokeWeight: weight
  })

  const clusterRenderer = {
    render: ({ count, position }) =>
      new google.maps.Marker({
        position,
        icon: dot('#0d0f14', Math.min(26, 14 + Math.log2(count) * 2.2), '#ffffff', 2),
        label: { text: String(count), color: '#ffffff', fontSize: '13px', fontWeight: '600', fontFamily: 'Inter Tight, sans-serif' },
        zIndex: Number(google.maps.Marker.MAX_ZINDEX) + count
      })
  }

  function drawMarkers() {
    clearMarkers()
    if (located.length === 0) return

    const bounds = new google.maps.LatLngBounds()
    for (const p of located) {
      const position = { lat: p.latitude, lng: p.longitude }
      const air = airOf(p.aqi)
      const marker = new google.maps.Marker({
        position,
        title: p.title,
        icon: dot(air.fill, 7, air.faint ? '#8d929c' : '#0d0f14', 2)
      })
      marker.addListener('click', () => openInfo(p, marker))
      markers.push(marker)
      markersByPropertyId[p.id] = marker
      bounds.extend(position)
    }

    if (window.markerClusterer?.MarkerClusterer) {
      markerCluster = new window.markerClusterer.MarkerClusterer({
        map,
        markers,
        renderer: clusterRenderer,
        algorithmOptions: { maxZoom: 15 } // past this zoom every listing stands alone
      })
    } else {
      markers.forEach(marker => marker.setMap(map))
    }

    if (!selectedPropertyId) {
      map.fitBounds(bounds)
      google.maps.event.addListenerOnce(map, 'idle', () => {
        if (map.getZoom() > 14) map.setZoom(14)
      })
    }
  }

  $: if (mapLoaded && located) drawMarkers()

  // A listing picked in the table or cards opens on the map
  $: if (mapLoaded && located && selectedPropertyId && markersByPropertyId[selectedPropertyId]) {
    const marker = markersByPropertyId[selectedPropertyId]
    map.setCenter(marker.getPosition())
    map.setZoom(16)
    openInfo(located.find(p => p.id === selectedPropertyId), marker)
  }

  onDestroy(clearMarkers)
</script>

<div class="mt-2 grid gap-x-6 gap-y-5 min-[861px]:grid-cols-[calc(var(--side)-24px)_minmax(0,1fr)]">
  <div class="order-2 min-[861px]:order-1">
    <p><b class="font-semibold">{group(located.length)}</b> <span class="text-mid">on the map, up to 500 at a time</span></p>
    <h2 class="mt-5 font-semibold">Air quality (AQI)</h2>
    <ul class="mt-2 grid gap-1.5 text-mid">
      {#each [...AIR, NO_AIR] as a (a.label)}
        <li class="flex items-center gap-2.5">
          <span class="size-3 shrink-0 rounded-full" style="background:{a.fill};box-shadow:inset 0 0 0 2px {a.faint ? '#b9bdc5' : '#0d0f14'}"></span>
          {a.label}
        </li>
      {/each}
    </ul>
    <label class="mt-5 flex w-fit cursor-pointer items-center gap-2.5 font-medium">
      <input type="checkbox" class="size-4" bind:checked={showAir} disabled={!mapLoaded} />
      Show air quality layer
    </label>
  </div>

  <div class="relative order-1 h-[calc(100dvh-170px)] min-h-[420px] overflow-hidden rounded-[3px] bg-wash min-[861px]:order-2">
    <div bind:this={mapContainer} class="size-full"></div>
    {#if loadError || !mapLoaded || located.length === 0}
      <div class="absolute inset-0 grid place-items-center bg-wash p-6 text-center" role="status">
        <p class="max-w-[44ch] text-[17px]">
          {#if loadError}
            {loadError}
          {:else if !mapLoaded}
            Loading the map…
          {:else}
            None of these listings has a known address yet. Locations are added every hour.
          {/if}
        </p>
      </div>
    {/if}
  </div>
</div>
