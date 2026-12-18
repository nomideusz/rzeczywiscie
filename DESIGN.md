---
name: Kruk
description: Property listings read by one big number
colors:
  ink: "#0d0f14"
  mid: "#5b606b"
  faint: "#6f7580"
  wash: "#f3f4f6"
  track: "#eceef1"
  paper: "#ffffff"
  ink-hover: "#2c313c"
  track-hover: "#dfe2e7"
  switch-text: "#4c515b"
  disabled: "#686d77"
  panel-text: "#b4b9c3"
  panel-field: "#262a34"
  panel-placeholder: "#a0a6b1"
  chart-second: "#9399a4"
  chart-third: "#d3d6dc"
  chart-grid: "#e4e6ea"
  chart-base: "#b9bdc5"
typography:
  wordmark:
    fontFamily: "Kruk Wordmark, Inter Tight, sans-serif"
    fontSize: "27px"
    fontWeight: 600
    lineHeight: 1
    letterSpacing: "0.004em"
  big-number:
    fontFamily: "Inter Tight, ui-sans-serif, system-ui, sans-serif"
    fontSize: "calc(22px + 46px * var(--w, .2))"
    fontWeight: 700
    lineHeight: 0.88
    letterSpacing: "calc(-.012em - .028em * var(--w, .2))"
  figure-lead:
    fontFamily: "Inter Tight, ui-sans-serif, system-ui, sans-serif"
    fontSize: "52px"
    fontWeight: 700
    lineHeight: 1
    letterSpacing: "-0.038em"
  figure:
    fontFamily: "Inter Tight, ui-sans-serif, system-ui, sans-serif"
    fontSize: "30px"
    fontWeight: 700
    lineHeight: 1
    letterSpacing: "-0.025em"
  heading:
    fontFamily: "Inter Tight, ui-sans-serif, system-ui, sans-serif"
    fontSize: "22px"
    fontWeight: 600
    lineHeight: 1.15
    letterSpacing: "-0.012em"
  title:
    fontFamily: "Inter Tight, ui-sans-serif, system-ui, sans-serif"
    fontSize: "17px"
    fontWeight: 600
    letterSpacing: "-0.004em"
  control:
    fontFamily: "Inter Tight, ui-sans-serif, system-ui, sans-serif"
    fontSize: "16px"
    fontWeight: 600
  body:
    fontFamily: "Inter Tight, ui-sans-serif, system-ui, sans-serif"
    fontSize: "15px"
    fontWeight: 400
    lineHeight: 1.4
    fontFeature: "tnum"
  label:
    fontFamily: "Inter Tight, ui-sans-serif, system-ui, sans-serif"
    fontSize: "13px"
    fontWeight: 400
rounded:
  tag: "2px"
  photo: "3px"
  control: "4px"
  switch: "6px"
spacing:
  gut: "clamp(16px, 3.3vw, 56px)"
  side: "25%"
  bar: "66px"
  row: "7px"
  list-gap: "34px"
  section-gap: "44px"
components:
  filter-button:
    backgroundColor: "{colors.ink}"
    textColor: "{colors.paper}"
    typography: "{typography.control}"
    rounded: "{rounded.control}"
    height: "40px"
    padding: "0 16px"
  filter-button-hover:
    backgroundColor: "{colors.ink-hover}"
  chip:
    textColor: "{colors.ink}"
    rounded: "{rounded.control}"
    height: "34px"
    padding: "0 10px"
  chip-hover:
    backgroundColor: "{colors.wash}"
  switch:
    backgroundColor: "{colors.track}"
    textColor: "{colors.switch-text}"
    rounded: "{rounded.switch}"
    padding: "3px"
  switch-selected:
    backgroundColor: "{colors.paper}"
    textColor: "{colors.ink}"
    rounded: "{rounded.control}"
    height: "34px"
    padding: "0 13px"
  filter-panel:
    backgroundColor: "{colors.ink}"
    textColor: "{colors.paper}"
    padding: "28px clamp(16px, 3.3vw, 56px) 24px"
  panel-field:
    backgroundColor: "{colors.panel-field}"
    textColor: "{colors.paper}"
    rounded: "{rounded.control}"
    height: "42px"
    padding: "0 12px"
  panel-submit:
    backgroundColor: "{colors.paper}"
    textColor: "{colors.ink}"
    typography: "{typography.control}"
    rounded: "{rounded.control}"
    height: "42px"
    padding: "0 20px"
  panel-submit-hover:
    backgroundColor: "{colors.track-hover}"
  button:
    backgroundColor: "{colors.track}"
    textColor: "{colors.ink}"
    rounded: "{rounded.control}"
    height: "38px"
    padding: "0 14px"
  button-hover:
    backgroundColor: "{colors.track-hover}"
  button-disabled:
    backgroundColor: "{colors.wash}"
    textColor: "{colors.disabled}"
  button-main:
    backgroundColor: "{colors.ink}"
    textColor: "{colors.paper}"
    rounded: "{rounded.control}"
    height: "38px"
    padding: "0 14px"
  button-main-hover:
    backgroundColor: "{colors.ink-hover}"
  button-main-disabled:
    backgroundColor: "{colors.disabled}"
  input:
    backgroundColor: "{colors.wash}"
    textColor: "{colors.ink}"
    rounded: "{rounded.control}"
    height: "40px"
    padding: "0 11px"
  tag:
    backgroundColor: "{colors.ink}"
    textColor: "{colors.paper}"
    rounded: "{rounded.tag}"
    padding: "3px 6px 4px"
  tag-soft:
    backgroundColor: "{colors.track}"
    textColor: "{colors.ink}"
    rounded: "{rounded.tag}"
    padding: "3px 6px 4px"
---

# Design System: Kruk

## Overview

**Creative North Star: "One Big Number"**

Each listing leads with one number, usually zł/m². The further the price sits below the local median, the larger the number is drawn. Someone scrolling the page sees the cheap listings before reading a word.

Everything else stays quiet so that size can carry meaning: Swiss, monochrome, left-aligned on one shared edge, with white space instead of lines and boxes. The first row of data starts high on the page. There is no hero, no intro text and no visible page title above it.

This replaced a page with so many links and filters that it was hard to tell what did what. The few controls that remain each have one job and one place. Keep it that way when adding a page.

**Key Characteristics:**
- One large number per listing, sized by data
- Black, white and cool greys; photos bring the only colour
- Left quarter for numbers and headings, the rest for content
- No divider lines and no card boxes
- One black Filters button, removable chips, one grey switch
- All shared styling lives in `k-` classes in `assets/css/app.css`

## Colors

Near-black ink on white, with cool greys that rank information by importance.

The first five names are Tailwind theme colours (`text-mid`, `bg-wash` and so on). The others are written as plain values inside the `k-` classes or the charts. Reach them through the class, not by copying the value.

### Primary
- **Ink** (`ink`): text, big numbers, the Filters button, the filter panel, the main button, focus outlines. Hover is `ink-hover`.

### Neutral
- **Paper** (`paper`): the page, and the selected part of a switch.
- **Mid** (`mid`): secondary text such as place, area, age, notes, inactive nav links and field labels.
- **Faint** (`faint`): table headings, and titles the person has already opened. It is the lightest text grey on white (4.6:1).
- **Wash** (`wash`): row hover, text fields, empty photos, disabled buttons.
- **Track** (`track`): the switch background, normal buttons, soft tags, the empty part of a meter. Button hover is `track-hover`.
- **Panel greys** (`panel-text`, `panel-field`, `panel-placeholder`): labels, fields and placeholders on the black panel only.
- **Chart greys** (`chart-second`, `chart-third`, `chart-grid`, `chart-base`): second and third series, scale lines, baseline. Ink is always the first series: OLX is ink, Otodom is `chart-second`.

### Named Rules
**The No Hue Rule.** No state, score, source or warning gets a hue. Use size, weight, an arrow, an icon or a word. "Good" is a heavier ink number, never green.

**The Black Means Act Rule.** A large black surface is either the main action or the open filter panel. One main button per form or task.

## Typography

**Text Font:** Inter Tight (with ui-sans-serif, system-ui, sans-serif), self-hosted, weights 400 to 700, with Polish letters
**Logo Font:** Kruk Wordmark, a file that holds only the letters K, r, u, k

Inter Tight is approved by the owner. A detector that flags Inter as overused does not apply here.

### Hierarchy
- **Big number** (`k-big`, 700, 22px to 68px, line-height .88): the lead number of a listing. Range by context: table 22 to 68px, table below 1180px 20 to 44px, phone table 26 to 60px, cards 26 to 52px. Tracking tightens as it grows.
- **Figure** (`<.fig>`, 700, 30px; with `lead` 52px, 42px on phones): totals on Stats and Admin. One lead figure per group.
- **Heading** (`k-section h2`, 600, 22px): section titles in the left quarter. Subheadings (`h3`) are 17px, 600.
- **Title** (`k-title`, 600, 17px): listing titles. Price (`k-price`) is the same size at 500.
- **Control** (16px, 500 to 700): nav, Filters, chips. Switch options and `k-btn` are 15px.
- **Body** (400, 15px, line-height 1.4): everything else. Notes stop at 60ch, explanations at 68ch.
- **Label** (400, 13px): table headings, field labels, hints. Tags are 12px, 600.

### Named Rules
**The Aligned Digits Rule.** Body text uses tabular digits, so columns line up. `k-big` and `k-fig` switch to normal digits because large tabular digits look loose. Right-align number columns with `is-num`.

**The Plain Label Rule.** Labels are sentence case at normal tracking. No uppercase labels and no small heading above a heading.

## Layout

**One shared edge.** The left quarter (`--side`) holds the logo, the count, the big numbers and section headings. Nav, Filters, titles and content all start on the line after it. `--gut` is the page margin. Use these variables; never type 25% or a page margin by hand.

| Width | What changes |
|---|---|
| above 1180px | `--side` 25%, `--bar` 66px, full table, filter panel in one row |
| 1180px and below | `--side` 24%, smaller table numbers, place moves under the title, item photos hidden, panel in four columns |
| 860px and below | `--side` 0, `--bar` 58px, single column, each table row becomes a block led by its number, AQI hidden, chips replaced by a count on the Filters button, panel in two columns |

In templates, match these with `min-[861px]:` and `min-[1181px]:`, not Tailwind's default `sm`, `md`, `lg`.

**Spacing.** Table rows have 7px above and below; the number's size sets the row height. List items sit 34px apart (40px on phones), cards 44px by 28px, sections 44px apart (40px on phones).

### Adding a page

1. Wrap it in `<Layouts.app flash={@flash} current_path={@current_path}>`. This gives the logo, nav, footer and messages. `current_path` comes from the router's `live_session` hook.
2. Start with `<h1 class="sr-only">`. The nav already shows where you are.
3. Add one `k-bar`: `k-count` on the left, `k-tools` in the middle, at most one `k-switch` on the right. On Stats the long region switch sits in `k-tools` with `is-wrap` instead. Add `is-plain` when there is no Filters button (it then stops sticking on phones), or `is-stacked` when the switch needs its own line on phones.
4. Put content straight below:
   - listings to compare: `k-page` with `k-table`, or `k-cards`
   - ranked or saved listings: `k-page` with `k-list` and `k-item`
   - reports and settings: one `<.section title="...">` per topic, which brings its own margins, so no `k-page` around it
5. Cover the empty, loading and missing-value cases (see Components).

**The High Table Rule.** Only the header and one bar may sit above the first row. Put explanations below the list or in a section note.

**The Four Links Rule.** The nav is Properties, Deals, Favorites, Stats. Admin is a small footer link. A new view of existing data is a switch option, not a fifth link.

## Elevation & Depth

The page is flat. Space and grey fills separate things. Shadows belong only to things that really sit above something else.

### Shadow Vocabulary
- **Selected option** (`box-shadow: 0 1px 3px rgb(13 15 20 / .16)`): the white part of a switch.
- **Floating** (`box-shadow: 0 16px 40px rgb(13 15 20 / .22)`): the hover preview and the flash message.

**Layer order:** table headings 4, bar 5, preview 20, flash 50. The filter panel is a native popover, so it is above all of them.

**The No Lines Rule.** No borders, dividers, striped rows or boxes around content. If two things run together, add space. Chart scale lines and link underlines are the only lines.

## Shapes

Corners are nearly square and grow with the object: tags 2px, photos and map 3px, buttons, fields and floating panels 4px, switch 6px. The filter panel runs edge to edge with square corners. Map dots are the only circles.

**Logo.** The raven is black and 34px high, with "Kruk" beside it at 27px in the wordmark font, 13px apart. Use the `k-brand` markup in `layouts.ex`. Keep the .004em letter spacing: the letters are evenly set on purpose, and an earlier tighter version was rejected. The wordmark font cannot set any other text.

**Icons.** Heroicons only, as `<.icon name="hero-..." />` in HEEx or `<span class="hero-...">` in Svelte. Mini icons at 16 to 20px sit beside text. Outline star means not saved, solid star means saved.

## Components

Use these HEEx helpers before writing markup. From `ListingComponents`: `section`, `fig`, `meter`, `choice`, `option_list`, `panel_input`, `panel_select`, `price_line`, `source_link`, `photo`. From `CoreComponents`: `button`, `input`, `table`, `icon`, `flash`.

### The big number (`k-big`)
The signature. Set `--w` from 0 to 1 on the number or its row; the CSS does the rest.

```heex
<p class="k-lead">
  <span class="k-big" style={"--w: #{weight(p.price_vs_median)}"}>{group(per_sqm(p))}</span>
  <small>zł/m²</small>
</p>
```

- `weight(pct)` takes the percentage against the local median. 32% or more below gives the largest number, 18% or more above the smallest, in six steps. No median gives .2, which stays small.
- For another measure use `scale(share)`. Deals does this for points, AI score and price cuts. Larger must always mean a better find.
- Show the percentage next to it as `k-pct`. Add `is-good` at 10% or more below.
- Svelte uses the same functions from `assets/js/listing.js`. Change both files together.

**The Honest Size Rule.** Number size always comes from data. Never enlarge a number for decoration, and never use two big numbers on one listing.

### Filters (`k-filter`, `k-chips`, `k-panel`)
One black button opens one full-width black panel directly under the bar.

- The button uses `popovertarget`; the panel has `popover="auto"`, `role="dialog"` and a label, and must be inside `.k-bar`. `app.js` then places it under the bar.
- Inside: `k-fields` with `option_list` for short choices and `panel_input` or `panel_select` for the rest. All options are visible as words; the chosen one is white and bold.
- Changes apply at once. `k-done` holds the white `k-go` button ("Show 143 listings"), which only closes the panel, and "Clear all".
- Each active filter is one chip with an x. A price range is one chip. Removing a chip moves keyboard focus to the next one.
- Never put a filter loose in the bar. `assets/svelte/FilterBar.svelte` and `deals_live.ex` are the two examples.

### Switch (`k-switch`)
Grey track, white selected part. For views, regions or sort order, where exactly one is on. Use buttons with `aria-pressed`, or links with `aria-current`; the selected style depends on those attributes. Inside a section use `<.choice>`, which adds a label and wraps.

### Buttons and links
- **Normal** (`k-btn`): grey, for Refresh, page steps and row actions. `is-small` (30px) in tables.
- **Main** (`k-btn is-main`): black, for submitting a form or the one key action.
- **Text action** (`k-link`): underlined and 600 weight; the underline thickens on hover.
- Titles, places and source links have no underline until hover. Links to a source ad open in a new tab and carry the up-right arrow.
- Disabled buttons turn grey with a readable label. Focus is a 2px ink outline with a 3px offset, white on black surfaces.

### Fields
On the page: `k-label` around a `k-input`, with a grey fill and no border. Focus adds a 2px ink outline. Errors use an icon, bold text and an ink outline, never red. On the black panel: `k-field`.

### Listings table (`k-table`)
Fixed layout with set column widths, so a new column means taking width from another at both 1180px and above, and giving it a place in the phone block. Headings are buttons and stick under the bar; the sorted one is bold ink with an arrow and `aria-sort`. Rows turn `wash` on hover, and the title opens a photo preview on devices with a mouse.

Opened listings (`k-seen`) lose weight and darkness but stay in place.

For any other table use `k-grid` inside `k-wide`, which scrolls sideways on phones. Use `k-scroll` for long ones.

### Cards and list items
- **Card** (`k-card`): a 3:2 photo, then number, title, place, price and facts. No box, border or shadow.
- **List item** (`k-item`): `k-lead`, `k-body`, `<.photo>`, `k-facts`, in that order. Reasons go in `k-why` with the key words in `<b>`; long text goes in a `k-more` disclosure.

### Tags (`k-tag`)
- **New** (black): listed under 24 hours ago. Hidden while sorting by age, because then every visible row would carry it.
- **Soft** (`is-soft`): a plain fact that changes how to read the row, such as Rent or Offline. Rent is hidden once an offer filter is on. Outside a `k-name` row add `inline-block`.

### Figures, meters, charts
- `<dl class="k-figs">` with `<.fig label value hint>`: the number first, its label under it. No tiles.
- `<.meter pct={...} />`: a 6px bar for a share.
- Charts are SVG inside `k-chart`, ink first and greys after, values written directly on the chart, `k-key` squares for the legend. Give each SVG an `aria-label`, and line charts a "Show as a table" link.

### States and wording
- **Empty:** one sentence in `k-empty` saying why, with a `k-link` to the way out.
- **Loading:** keep the old content and add `k-busy`, which dims it after .25s. No skeletons.
- **Missing:** "—" in a number column, words where there is room ("Price not given", "No photo"). Never 0 and never hidden.
- **Messages:** use the flash, black at the bottom right.
- **Numbers:** `group`, `zloty`, `signed`, `plural`, `age` and `ago` handle spacing and units: 1 234 567 zł, −12%, 5 h. Units go in the column heading, not in each cell; phone rows have no headings, so they add the unit.
- **Voice:** plain, short, sentence case, no sales words.

### Motion
Almost none: the chevron turns in .2s, waiting content fades, flashes ease in and out. Everything respects the reduced-motion setting. Rows and numbers do not animate.

## Do's and Don'ts

### Do:
- **Do** check for an existing `k-` class first. Add a new shared one to `app.css` under `@layer components`, with its 1180px and 860px behaviour.
- **Do** use Tailwind utilities for one-off spacing and alignment, with the theme names (`text-mid`, `bg-wash`).
- **Do** start content on the `--side` line and put the first row right under the bar.
- **Do** keep `listing.js` and `listing_components.ex` in step when wording, formats or number sizing change.
- **Do** give icon-only buttons an `aria-label` and extra meaning a text form (`sr-only`), as the star and opened rows do.

### Don't:
- **Don't** add a hue, gradient, border, divider or card box.
- **Don't** size a big number by taste. Set `--w` through `weight` or `scale`.
- **Don't** add a fifth nav link, a second Filters button or a second switch to the bar.
- **Don't** put a title block, summary tiles or help text above the first listing.
- **Don't** show "New" while the list is sorted by age.
- **Don't** use daisyUI, `@apply` or inline scripts. Scripts go in `assets/js`.
- **Don't** set the word "Kruk" in the logo in Inter Tight, or tighten its letters.
