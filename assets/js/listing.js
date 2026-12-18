// Shared wording and numbers for the listing views (table, cards, map).

// 1234567 -> "1 234 567", grouped from four digits up, with spaces that never wrap
export const group = n => String(Math.round(n)).replace(/\B(?=(\d{3})+(?!\d))/g, "\u00a0")

export const plural = (n, word) => `${group(n)} ${word}${n === 1 ? "" : "s"}`

export const pricePerSqm = p => (p.price && p.area_sqm > 0 ? p.price / p.area_sqm : null)

// 0..1: how large a listing's number is drawn. 1 is 32% or more below the local
// median, 0 is 18% or more above it. Listings without a median stay small.
export function weight(pct) {
    if (pct == null) return 0.2
    return Math.round(Math.min(1, Math.max(0, (18 - pct) / 50)) * 6) / 6
}

export const signed = pct => `${pct > 0 ? "+" : pct < 0 ? "−" : ""}${Math.abs(pct)}%`

export const medianNote = p =>
    p.price_vs_median == null
        ? null
        : `Against the median zł/m² of ${group(p.price_median_n || 0)} comparable listings in this area`

const HOUR = 3600000

export function age(iso) {
    if (!iso) return "—"
    const hours = (Date.now() - new Date(iso)) / HOUR
    if (hours < 1) return `${Math.max(1, Math.round(hours * 60))} min`
    if (hours < 24) return `${Math.floor(hours)} h`
    return `${Math.floor(hours / 24)} d`
}

export const isNew = iso => Boolean(iso) && Date.now() - new Date(iso) < 24 * HOUR

export function place(p) {
    const district = p.district && !p.city?.includes(p.district) ? p.district : null
    return [p.city, district].filter(Boolean).join(", ") || "Place not given"
}

export const address = p => [place(p), p.street].filter(Boolean).join(", ")

export const sourceName = source => ({olx: "OLX", otodom: "Otodom"})[source] || source

// [stored value, name], in the order the filters list them
export const TYPES = [
    ["mieszkanie", "Apartment"], ["dom", "House"], ["pokój", "Room"],
    ["działka", "Plot"], ["lokal użytkowy", "Commercial"], ["garaż", "Garage"]
]
export const typeName = type => (TYPES.find(([value]) => value === type) || [null, type])[1]

// The analyser writes "Skipped ..." when it had nothing to read
export const aiSummary = p => (p.llm_summary && !p.llm_summary.includes("Skipped") ? p.llm_summary : null)

const SELLER = {motivated: "motivated seller", very_motivated: "very motivated seller"}

export function aiVerdict(p) {
    const parts = []
    if (p.llm_investment_score != null && p.llm_analyzed_at) parts.push(`AI score ${p.llm_investment_score} of 10`)
    if (SELLER[p.llm_motivation]) parts.push(SELLER[p.llm_motivation])
    return parts.join(", ")
}
