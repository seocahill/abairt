import { Controller } from "@hotwired/stimulus"
import { COMPACT_PLAYER_QUERY } from "lib/compact_player"

// The compact docked player on phones (f315_compact_player), on the same
// element as the waveform controller. More opens a sheet with the controls
// that don't fit the row; Escape, a tap outside or sharing closes it and puts
// focus back on More; tabbing out of it closes it too. From 640px the sheet is display: contents (CSS), so its
// controls sit in the bar as before and it is not a dialog.
// It also publishes the bar's height as --rd-player-height, which keeps a
// focused line clear of the bar (scroll-padding in redesign.css.erb).
export default class extends Controller {
  static targets = ["button", "sheet", "speed", "speedChoice"]

  connect() {
    this.query = window.matchMedia(COMPACT_PLAYER_QUERY)
    this.onMediaChange = () => this.applyLayout()
    this.query.addEventListener("change", this.onMediaChange)
    this.onDocumentClick = (event) => this.closeIfOutside(event)
    document.addEventListener("click", this.onDocumentClick)

    this.bar = this.element.closest(".rd-player") || this.element
    this.observer = new ResizeObserver(() => this.measure())
    this.observer.observe(this.bar)

    this.applyLayout()
    this.syncSpeed()
  }

  disconnect() {
    this.query.removeEventListener("change", this.onMediaChange)
    document.removeEventListener("click", this.onDocumentClick)
    this.observer.disconnect()
    clearTimeout(this.shareTimer)
    document.documentElement.style.removeProperty("--rd-player-height")
  }

  toggle() {
    this.isOpen ? this.close() : this.open()
  }

  open() {
    this.sheetTarget.toggleAttribute("data-open", true)
    this.buttonTarget.setAttribute("aria-expanded", "true")
    this.controls()[0]?.focus()
  }

  close({ restoreFocus = true } = {}) {
    clearTimeout(this.shareTimer)
    if (!this.isOpen) return
    this.sheetTarget.removeAttribute("data-open")
    this.buttonTarget.setAttribute("aria-expanded", "false")
    if (restoreFocus) this.buttonTarget.focus()
  }

  get isOpen() {
    return this.sheetTarget.hasAttribute("data-open")
  }

  // Escape closes the sheet, and only the sheet (not Focus mode as well).
  escape(event) {
    if (!this.isOpen) return
    event.preventDefault()
    event.stopPropagation()
    this.close()
  }

  // Tabbing out of the sheet closes it, so it never covers the focused line.
  focusLeft(event) {
    const next = event.relatedTarget
    if (!this.isOpen || !next) return
    if (this.sheetTarget.contains(next) || this.buttonTarget.contains(next)) return
    this.close({ restoreFocus: false })
  }

  closeIfOutside(event) {
    if (!this.isOpen) return
    if (this.sheetTarget.contains(event.target) || this.buttonTarget.contains(event.target)) return
    this.close()
  }

  // After Share: at once from the phone's share sheet; a copied link first
  // shows "Link copied" for a moment.
  shared(event) {
    if (!this.isOpen) return
    clearTimeout(this.shareTimer)
    if (event.detail?.copied) {
      this.shareTimer = setTimeout(() => this.close(), 1200)
    } else {
      this.close()
    }
  }

  // The sheet's speed choices drive the bar's Speed select, so the waveform
  // controller and the , and . keys keep one speed.
  chooseSpeed(event) {
    this.speedTarget.value = event.currentTarget.dataset.speed
    this.speedTarget.dispatchEvent(new Event("change", { bubbles: true }))
  }

  syncSpeed() {
    if (!this.hasSpeedTarget) return
    this.speedChoiceTargets.forEach((choice) => {
      choice.setAttribute("aria-pressed", String(choice.dataset.speed === this.speedTarget.value))
    })
  }

  // A dialog only where it is one: on phones.
  applyLayout() {
    if (this.query.matches) {
      this.sheetTarget.setAttribute("role", "dialog")
      this.sheetTarget.setAttribute("aria-label", "Player options")
    } else {
      this.close({ restoreFocus: false })
      this.sheetTarget.removeAttribute("role")
      this.sheetTarget.removeAttribute("aria-label")
    }
    this.measure()
  }

  measure() {
    const height = Math.ceil(this.bar.getBoundingClientRect().height)
    document.documentElement.style.setProperty("--rd-player-height", `${height}px`)
  }

  controls() {
    return [...this.sheetTarget.querySelectorAll("button, select, input, a[href]")]
      .filter((control) => control.getClientRects().length && !control.disabled)
  }
}
