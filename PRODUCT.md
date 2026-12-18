# Product

<!-- impeccable:product-schema 1 -->

> Users, purpose, positioning and principles are carried over from the sibling `kruk` repository's PRODUCT.md, which describes the same product. Capabilities are read from this repository. Fields marked *(inferred)* were not confirmed by the owner in an interview for this codebase.

## Platform

web

## Users

Three audiences, weighted equally:

- **People looking for a home** who are buying or renting a flat, house, room or plot, and are tired of checking two portals.
- **The owner and their close circle**, who use Kruk as their own daily feed for their own search.
- **Investors and flippers** who scan the market for deals: what is new, what is cheap per m², and what changed.

They share one job: get through many listings fast, compare them on hard numbers (price, area, rooms, location), and open only the few worth a closer look.

## Product Purpose

Kruk is a real estate aggregator for southern Poland. It scrapes listings from OLX and Otodom, stores them, scores them, and lets people filter, compare, save and follow them in one place. It works when someone can scan the current market in one sitting and decide quickly which listings deserve a click-through to the original ad.

Scope (owner decision, 2026-12-18): Kruk is one app, Properties. The demo apps that shared this codebase (Draw, Kanban, Counter, Pixels, Friends, Life, Example, the old home page) are removed in code; their database tables stay.

## Positioning

- **One feed for both portals.** OLX and Otodom listings sit in a single list.
- **No portal noise.** No ads, promoted placements or dark patterns. Listings are ordered by data, never by who paid.
- **Numbers the portals do not show.** Price against the local median, price per m², price history and drops, days on the market, air quality at the address.
- **Machine reading of long descriptions.** An LLM summary and judgment per listing (investment score, seller motivation, condition, red flags).

## Operating Context

- **Properties** (`/real-estate`): filters (region, sale or rent, property type, search text, city, price, area, rooms, source), three views (table, cards, map), sortable columns, 50 per page, favourites, link out to the source ad.
- **Favorites** (`/favorites`): saved listings with notes, sorting and totals.
- **Stats** (`/stats`): market statistics per region, with region comparison, trends, price by city and district, sources, data quality, recent price drops.
- **Deals** (`/deals`): three views. Scored opportunities in Kraków, listings read by the AI model (filterable by score, seller, condition, urgency and red flags), and recent price drops. The old `/hot-deals` and `/llm-results` addresses redirect here.
- **Admin** (`/admin`, password protected): scraping and maintenance jobs, job queue, saved-search email alerts, listing management.
- **URL Inspector** (`/url-inspector`): a debug table, linked from nowhere.
- Users switch between Kruk and the source ad; every listing links out.
- Coverage is the voivodeships the scrapers cover: Małopolskie, Podkarpackie, Śląskie, Opolskie, Dolnośląskie. This is a fact about the data, not a positioning claim.

## Capabilities and Constraints

- No accounts. Favourites are tied to a browser fingerprint computed on the server.
- Interface text is English with Polish domain terms (sprzedaż, wynajem, mieszkanie, dom, zł/m²) and Polish listing content. Undecided: whether the interface should move to Polish, as the sibling `kruk` repository did.
- Data quality varies: any field except title, URL and source can be missing (price, area, rooms, image, district, coordinates, air quality, LLM analysis). Every view has to handle gaps cleanly.
- Open gap: the same property listed on both OLX and Otodom shows up twice.
- Stack: Phoenix 1.8 LiveView with LiveSvelte (Svelte 5, server-side rendered through Node), Tailwind v4, PostgreSQL, Oban jobs. Project rules (AGENTS.md) ask for hand-built Tailwind components instead of daisyUI, forbid `@apply`, and forbid inline scripts in templates.
- The map uses Google Maps and needs `GOOGLE_MAPS_API_KEY`.

## Brand Commitments

- Name: **Kruk** (Polish for "raven"), live at kruk.zaur.app. The logo is a raven next to the word "Kruk".
- Voice: plain and factual. No sales copy.

## Evidence on Hand

- Real listing data in the `rzeczywiscie_dev` database (dev) and in production.
- No testimonials, user counts, press or benchmarks exist. Do not make any up, including listing counts or coverage claims beyond what the data shows.

## Product Principles

1. **Data over decoration.** Every pixel should help compare listings. Numbers (price, zł/m², area, rooms) come first.
2. **Neutral ranking.** Order comes from the user's sort and filters, never from promotion.
3. **Honest about gaps.** Show missing data as missing; never hide it or fake it.
4. **Kruk is the scanner, the source is the destination.** Make the jump to the original ad fast and obvious.
5. **One app.** Listings, favourites, stats, deals and admin are parts of one product with one navigation.
