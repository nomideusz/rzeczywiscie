// If you want to use Phoenix channels, run `mix help phx.gen.channel`
// to get started and then uncomment the line below.
// import "./user_socket.js"

// You can include dependencies in two ways.
//
// The simplest option is to put them in assets/vendor and
// import them using relative paths:
//
//     import "../vendor/some-package.js"
//
// Alternatively, you can `npm install some-package --prefix assets` and import
// them using a path starting with the package name:
//
//     import "some-package"
//

// Include phoenix_html to handle method=PUT/DELETE in forms and buttons.
import "phoenix_html"
// Establish Phoenix Socket and LiveView configuration.
import {Socket} from "phoenix"
import {LiveSocket} from "phoenix_live_view"
import topbar from "../vendor/topbar"
import {getHooks} from "live_svelte"
import * as Components from "../svelte/**/*.svelte"

const Hooks = {
    ...getHooks(Components),
    FlashAutoClose: {
        mounted() {
            // Auto-dismiss flash messages after 4 seconds
            this.timeout = setTimeout(() => {
                this.el.click() // Trigger the phx-click event to dismiss
            }, 4000)
        },
        destroyed() {
            if (this.timeout) {
                clearTimeout(this.timeout)
            }
        }
    }
}

let csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")
let liveSocket = new LiveSocket("/live", Socket, {
    hooks: Hooks, 
    params: {_csrf_token: csrfToken},
    // More tolerant reconnection for mobile
    reconnectAfterMs: (tries) => {
        // Reconnect quickly: 100ms, 200ms, 500ms, 1s, 2s, then every 5s
        return [100, 200, 500, 1000, 2000, 5000][tries - 1] || 5000
    },
    // Fall back to long polling if WebSocket fails
    longPollFallbackMs: 2500
})

// Show progress bar on live navigation and form submits - but not on initial connect
topbar.config({barColors: {0: "#0d0f14"}, shadowColor: "rgba(0, 0, 0, 0)"})
let initialLoad = true
window.addEventListener("phx:page-loading-start", info => {
    // Don't show topbar on initial page load - content is already there
    if (!initialLoad && info.detail.kind === "redirect") {
        topbar.show(200)
    }
})
window.addEventListener("phx:page-loading-stop", _info => {
    initialLoad = false
    topbar.hide()
})

// Filter panels open right under their bar. The bar is sticky, so measure it as
// the panel opens and while the page scrolls. The value lives on <html>, where
// LiveView patches don't reset it.
const placePanel = panel => {
    const bar = panel.closest(".k-bar")
    if (bar) document.documentElement.style.setProperty("--panel-top", `${Math.max(0, bar.getBoundingClientRect().bottom)}px`)
}
const replacePanel = () => {
    const panel = document.querySelector(".k-panel:popover-open")
    if (panel) placePanel(panel)
}
document.addEventListener("beforetoggle", e => {
    if (e.newState === "open" && e.target.matches(".k-panel")) placePanel(e.target)
}, true)
window.addEventListener("scroll", replacePanel, {passive: true})
window.addEventListener("resize", replacePanel, {passive: true})

// Handle CSV download from LiveView
window.addEventListener("phx:download_csv", (e) => {
    const {filename, data} = e.detail
    const blob = new Blob([data], {type: 'text/csv;charset=utf-8;'})
    const link = document.createElement('a')
    const url = URL.createObjectURL(blob)
    
    link.setAttribute('href', url)
    link.setAttribute('download', filename)
    link.style.visibility = 'hidden'
    
    document.body.appendChild(link)
    link.click()
    document.body.removeChild(link)
    
    URL.revokeObjectURL(url)
})

// connect if there are any LiveViews on the page
liveSocket.connect()

// Handle page visibility changes - prevent aggressive reconnects on mobile
document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "visible") {
        // Page became visible again - ensure socket is connected
        if (!liveSocket.isConnected()) {
            liveSocket.connect()
        }
    }
})

// expose liveSocket on window for web console debug logs and latency simulation:
// >> liveSocket.enableDebug()
// >> liveSocket.enableLatencySim(1000)  // enabled for duration of browser session
// >> liveSocket.disableLatencySim()
window.liveSocket = liveSocket
