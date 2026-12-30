// Read along that follows without fighting (flag f313_follow_along).
//
// The waveform controller says which line is playing on every tick; this
// acts only when that line changes. It moves the highlight and
// aria-current="true" to the new line, and scrolls to it only while
// following and only when it is not already fully in view, to the middle of
// the space between the top and the docked player.
//
// Following stops as soon as the listener scrolls the lines themselves
// (wheel, touch, PageUp/PageDown/Home/End/up and down arrows, even from a
// player button, or focus in a line's form). Scrolls made here are not listener input, so they never stop it.
// While it is stopped and the playing line is off screen, the "Back to the
// current line" pill shows above the player. Previous, Next, Replay, a
// tapped line, a moment link, the pill and Focus turn it back on.
//
// Focus mode (the redesign) always follows: there is no pill there.

const HIGHLIGHT = ["waveform-active-entry", "bg-blue-50", "border-blue-500", "border-2", "shadow-lg"]
const SCALE = "scale-[1.02]"
const SCROLL_KEYS = new Set(["PageUp", "PageDown", "Home", "End", "ArrowUp", "ArrowDown"])
const FIELDS = "input, textarea, select, [contenteditable]"
// Where those keys do something else: typing, and the player's sliders.
const KEY_OWNERS = `${FIELDS}, [role=slider]`
const PILL_GAP = 12
// A scroll this recent is still moving: don't start another one over it.
const SCROLL_SETTLE_MS = 800

export default class FollowAlong {
  // player: the waveform controller's element. pill: the wrapper of the
  // "Back to the current line" button, if the page has one. load(id): loads
  // more lines until that one is on the page; resolves when done. searching:
  // the page lists only the lines that match a search.
  constructor({ player, pill, load, searching }) {
    this.player = player
    this.pill = pill
    this.load = load
    this.searching = searching
    this.following = true
    this.started = false
    this.activeId = null
    this.activeEl = null
    this.loading = null
    this.lastScrollAt = -Infinity
  }

  connect() {
    this.listeners = [
      [window, "wheel", (event) => { if (event.deltaY && this.inLines(event.target)) this.pause() }],
      [window, "touchmove", (event) => { if (this.inLines(event.target)) this.pause() }],
      [document, "keydown", (event) => this.onKey(event)],
      [document, "focusin", (event) => this.onFocusIn(event)],
      [window, "rd-mode:change", (event) => { if (event.detail?.focused) this.resume() }],
      [window, "resize", () => this.schedulePill()],
      [this.scroller() || window, "scroll", () => this.schedulePill()]
    ]
    this.listeners.forEach(([target, name, handler]) => target.addEventListener(name, handler, { passive: true }))
  }

  disconnect() {
    this.listeners?.forEach(([target, name, handler]) => target.removeEventListener(name, handler, { passive: true }))
    cancelAnimationFrame(this.pillFrame)
  }

  // ─── What the player tells us ─────────────────────────────────────────────

  // The line under the playhead (its entry id), on every tick and seek.
  // Between lines there is none: the last line keeps its highlight.
  follow(id) {
    if (id == null) return
    if (id === this.activeId && this.activeEl?.isConnected) return

    const changed = id !== this.activeId
    this.activeId = id
    const el = this.entry(id)
    if (el) {
      this.highlight(el)
      if (changed && this.isFollowing()) this.reveal(el)
    } else if (changed) {
      this.clearHighlight()
      this.loadWhileFollowing(id)
    }
    this.updatePill()
  }

  // Playback starting for the first time turns following on.
  start() {
    if (this.started) return
    this.started = true
    this.resume()
  }

  // Previous, Next, Replay, a tapped line, a moment link, the pill, Focus.
  resume() {
    this.following = true
    this.updatePill()
    if (this.activeEl?.isConnected) {
      if (performance.now() - this.lastScrollAt > SCROLL_SETTLE_MS) this.reveal(this.activeEl)
    } else if (this.activeId != null) {
      this.loadWhileFollowing(this.activeId)
    }
  }

  // The pill: like resume, and the playing line takes the focus the pill had,
  // so a keyboard user carries on from there.
  resumeFromPill() {
    this.resume()
    const el = this.activeEl
    if (!el?.isConnected) return
    if (!el.hasAttribute("tabindex")) el.setAttribute("tabindex", "-1")
    el.focus({ preventScroll: true })
  }

  pause() {
    if (!this.following || this.inFocus()) return
    this.following = false
    this.updatePill()
  }

  // ─── The listener's own scrolling ─────────────────────────────────────────

  onKey(event) {
    if (!SCROLL_KEYS.has(event.key) || event.target.closest?.(KEY_OWNERS)) return
    this.pause()
  }

  // Typing in a line's form: that line must not scroll away.
  onFocusIn(event) {
    if (event.target.matches?.(FIELDS) && event.target.closest("#entries-container")) this.pause()
  }

  inLines(target) {
    const box = this.scroller()
    return box ? box.contains(target) : !!target
  }

  // ─── Highlight ────────────────────────────────────────────────────────────

  entry(id) {
    return document.getElementById(`dictionary_entry_${id}`)
  }

  highlight(el) {
    this.clearHighlight()
    el.classList.add(...HIGHLIGHT)
    if (!this.reducedMotion()) el.classList.add(SCALE)
    el.setAttribute("aria-current", "true")
    this.activeEl = el
  }

  // Also clears a highlight left by a line that was replaced or removed.
  clearHighlight() {
    document.querySelectorAll('.waveform-active-entry, [id^="dictionary_entry_"][aria-current="true"]').forEach(el => {
      el.classList.remove(...HIGHLIGHT, SCALE)
      el.removeAttribute("aria-current")
    })
    this.activeEl = null
  }

  // One load at a time, only while following, never for a search's results
  // (a line the search didn't list stays unlisted).
  loadWhileFollowing(id) {
    if (this.searching || this.loading || !this.isFollowing()) return
    this.loading = Promise.resolve(this.load(id)).catch(() => false).finally(() => {
      this.loading = null
      const el = this.activeId != null && this.entry(this.activeId)
      if (el) {
        if (el !== this.activeEl) this.highlight(el)
        if (this.isFollowing()) this.reveal(el)
        this.updatePill()
      } else if (this.activeId !== id) {
        this.loadWhileFollowing(this.activeId)
      }
    })
  }

  // ─── Scrolling ────────────────────────────────────────────────────────────

  isFollowing() {
    return this.following || this.inFocus()
  }

  inFocus() {
    return !!this.player.closest(".rd-focus")
  }

  reducedMotion() {
    return window.matchMedia?.("(prefers-reduced-motion: reduce)").matches
  }

  // The box the lines scroll in: the lines panel in the old layout, the
  // window (null) in the redesign. The same rule as infinite-scroll's.
  scroller() {
    return document.getElementById("entries-container")?.closest(".overflow-y-auto") || null
  }

  // Where a line can be seen, in viewport pixels: the scrolling box, less
  // the docked player bar over its bottom (its real height: a video makes it
  // taller).
  area() {
    const box = this.scroller()
    const rect = box
      ? box.getBoundingClientRect()
      : { top: 0, left: 0, right: document.documentElement.clientWidth, bottom: window.innerHeight }
    let bottom = Math.min(rect.bottom, window.innerHeight)
    const dock = this.player.closest(".rd-player")
    if (dock) bottom = Math.min(bottom, dock.getBoundingClientRect().top)
    // Centred on the lines, not the whole width (the redesign has a sidebar).
    const lines = document.getElementById("entries-container")?.getBoundingClientRect() || rect
    return {
      top: Math.max(rect.top, 0), bottom, left: lines.left, right: lines.right, boxBottom: rect.bottom
    }
  }

  fullyVisible(el, area = this.area()) {
    const rect = el.getBoundingClientRect()
    return rect.top >= area.top && rect.bottom <= area.bottom
  }

  outOfView(el, area = this.area()) {
    const rect = el.getBoundingClientRect()
    return rect.bottom <= area.top || rect.top >= area.bottom
  }

  // Puts the line in the middle of the visible space, unless it is already
  // all there. The bar's height as scroll-margin-bottom keeps it clear of
  // the bar; scroll-margin-top is set too, so the lines' own (made for
  // scrolling them to the top) doesn't push a line under a tall video bar.
  reveal(el) {
    const area = this.area()
    if (this.fullyVisible(el, area)) return
    el.style.scrollMarginTop = "0px"
    el.style.scrollMarginBottom = `${Math.max(area.boxBottom - area.bottom, 0)}px`
    this.lastScrollAt = performance.now()
    el.scrollIntoView({ behavior: this.reducedMotion() ? "auto" : "smooth", block: "center" })
  }

  // ─── "Back to the current line" ───────────────────────────────────────────

  schedulePill() {
    if (!this.pill || this.isFollowing()) return
    cancelAnimationFrame(this.pillFrame)
    this.pillFrame = requestAnimationFrame(() => this.updatePill())
  }

  updatePill() {
    if (!this.pill) return
    const area = this.area()
    const el = this.activeEl?.isConnected ? this.activeEl : null
    // A playing line not loaded yet is further down: the pill loads it. One a
    // search didn't list has no way back to offer.
    const unloaded = !el && this.activeId != null && !this.searching
    const show = !this.isFollowing() && (el ? this.outOfView(el, area) : unloaded)
    this.pill.classList.toggle("hidden", !show)
    if (!show) return

    Object.assign(this.pill.style, {
      left: `${area.left}px`,
      width: `${area.right - area.left}px`,
      bottom: `${window.innerHeight - area.bottom + PILL_GAP}px`
    })
    const below = !el || el.getBoundingClientRect().top >= area.bottom
    this.pill.querySelector("svg")?.classList.toggle("rotate-180", below)
  }
}
