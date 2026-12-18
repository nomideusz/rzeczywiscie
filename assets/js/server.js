import * as Components from "../svelte/**/*.svelte"
import {getRender} from "live_svelte"

const renderComponent = getRender(Components)

// Svelte's result has lazy getters that don't survive the trip to Elixir as
// JSON, which left the page empty until the JavaScript started. Copy them out.
export const render = (name, props, slots) => {
    const {head, body} = renderComponent(name, props, slots)
    return {head, html: body, css: {code: ""}}
}
