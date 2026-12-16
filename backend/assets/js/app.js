// Phoenix and LiveView, plus the page's hooks: hover tracing, the zoom of the map, and the
// time of the last Refresh in the user's own time zone.
import "phoenix_html"
import {Socket} from "phoenix"
import {LiveSocket} from "phoenix_live_view"

const reduceMotion = () => matchMedia("(prefers-reduced-motion: reduce)").matches

// Lights up a card's chain on the map: what has to merge before it, what waits for it, and the
// same piece of work in other repositories. `traces` is computed by the backend.
function trace(canvas, traces, id) {
  const t = id && traces[id]
  canvas.classList.toggle("focus", !!t)
  const up = new Set(t ? t.up : []), down = new Set(t ? t.down : []), mates = new Set(t ? t.mates : [])
  canvas.querySelectorAll(".card").forEach(el => {
    const c = el.dataset.id
    el.classList.toggle("hl", !!t && (c === id || up.has(c) || down.has(c) || mates.has(c)))
  })
  canvas.querySelectorAll(".edge").forEach(el => {
    const a = el.dataset.a, b = el.dataset.b
    const chain = el.classList.contains("ticket")
      ? (a === id || b === id)
      : ((a === id || up.has(a)) && (b === id || up.has(b))) || ((a === id || down.has(a)) && (b === id || down.has(b)))
    el.classList.toggle("hl", !!t && chain)
  })
}

const Hooks = {
  // The whole page: a click or Enter on a card opens its details, a click on the map's
  // background closes them. A click on a link is the link's.
  MapPage: {
    mounted() {
      this.el.addEventListener("click", ev => {
        if (ev.target.closest("a")) return
        const card = ev.target.closest(".card")
        if (card) return this.pushEvent("select", {id: card.dataset.id})
        if (ev.target.closest("#canvas") && this.el.dataset.pinned) this.pushEvent("close", {})
      })
      this.el.addEventListener("keydown", ev => {
        if (ev.key === "Enter" && ev.target.classList && ev.target.classList.contains("card"))
          this.pushEvent("select", {id: ev.target.dataset.id})
      })
    },
  },

  // The map: hovering traces a chain unless a card is pinned, and the zoom fits it to the width.
  MapCanvas: {
    mounted() {
      this.el.addEventListener("mouseover", ev => {
        if (this.el.dataset.pinned) return
        const card = ev.target.closest(".card")
        trace(this.el, this.traces(), card ? card.dataset.id : null)
      })
      this.el.addEventListener("mouseleave", () => {
        if (!this.el.dataset.pinned) trace(this.el, this.traces(), null)
      })
      this.apply()
    },
    updated() { this.apply() },
    traces() { return JSON.parse(this.el.dataset.traces) },
    apply() {
      trace(this.el, this.traces(), this.el.dataset.pinned || null)
      const scroll = this.el.parentElement
      this.el.style.zoom = this.el.dataset.fit === "true"
        ? Math.min(1, (scroll.clientWidth - 2) / Number(this.el.dataset.width)) : 1
    },
  },

  LocalTime: {
    mounted() { this.show() },
    updated() { this.show() },
    show() {
      const at = new Date(this.el.getAttribute("datetime"))
      this.el.textContent = at.toLocaleString(undefined, {dateStyle: "medium", timeStyle: "short"})
    },
  },
}

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")
const liveSocket = new LiveSocket("/live", Socket, {params: {_csrf_token: csrfToken}, hooks: Hooks})

// "Show in map" and the drawer's links: scroll the card into view once the page has updated.
window.addEventListener("phx:reveal", ({detail}) => {
  requestAnimationFrame(() => requestAnimationFrame(() => {
    const el = document.querySelector(`.card[data-id="${CSS.escape(detail.id)}"]`)
    if (el) el.scrollIntoView({block: "center", inline: "center", behavior: reduceMotion() ? "auto" : "smooth"})
  }))
})

liveSocket.connect()
window.liveSocket = liveSocket
