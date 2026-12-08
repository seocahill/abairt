import { Controller } from "@hotwired/stimulus"

// The phone menu. With f258 on the nav renders a "button" target, and the
// drawer then also manages inert, aria-expanded and focus, and keeps Tab
// inside the open menu (#258).
export default class extends Controller {
  static targets = ["drawer", "button", "closeButton"]

  connect() {
    this.handleKeyDown = this.handleKeyDown.bind(this)
    this.closeBeforeCache = this.closeBeforeCache.bind(this)
    document.addEventListener("keydown", this.handleKeyDown)
    document.addEventListener("turbo:before-cache", this.closeBeforeCache)
  }

  disconnect() {
    document.removeEventListener("keydown", this.handleKeyDown)
    document.removeEventListener("turbo:before-cache", this.closeBeforeCache)
  }

  get isOpen() {
    return this.drawerTarget.classList.contains("translate-x-0")
  }

  get accessible() {
    return this.hasButtonTarget
  }

  handleKeyDown(event) {
    if (!this.isOpen) return

    if (event.key === "Escape") {
      this.close()
    } else if (event.key === "Tab" && this.accessible) {
      this.keepFocusInside(event)
    }
  }

  toggle(event) {
    event.preventDefault()
    if (this.isOpen) {
      this.close()
    } else {
      this.open()
    }
  }

  open() {
    this.drawerTarget.classList.remove("translate-x-full")
    this.drawerTarget.classList.add("translate-x-0")
    if (!this.accessible) return

    this.drawerTarget.inert = false
    this.buttonTarget.setAttribute("aria-expanded", "true")
    if (this.hasCloseButtonTarget) this.closeButtonTarget.focus()
  }

  close({ restoreFocus = true } = {}) {
    const wasOpen = this.isOpen
    this.drawerTarget.classList.remove("translate-x-0")
    this.drawerTarget.classList.add("translate-x-full")
    if (!this.accessible) return

    this.drawerTarget.inert = true
    this.buttonTarget.setAttribute("aria-expanded", "false")
    if (wasOpen && restoreFocus) this.buttonTarget.focus()
  }

  // Back to a page shouldn't show the menu still open from Turbo's cache.
  closeBeforeCache() {
    if (this.isOpen) this.close({ restoreFocus: false })
  }

  // The open menu covers the page, so Tab wraps around its own controls
  // instead of reaching ones hidden behind it.
  keepFocusInside(event) {
    const focusable = [...this.drawerTarget.querySelectorAll("a[href], button:not([disabled]), input:not([disabled])")]
    if (focusable.length === 0) return

    const first = focusable[0]
    const last = focusable[focusable.length - 1]
    const inside = this.drawerTarget.contains(document.activeElement)
    if (event.shiftKey && (document.activeElement === first || !inside)) {
      event.preventDefault()
      last.focus()
    } else if (!event.shiftKey && (document.activeElement === last || !inside)) {
      event.preventDefault()
      first.focus()
    }
  }
}
