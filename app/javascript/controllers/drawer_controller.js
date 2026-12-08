import { Controller } from "@hotwired/stimulus"

// The phone menu. With f258 on the nav renders a "button" target, and the
// drawer then also manages inert, aria-expanded and focus (#258).
export default class extends Controller {
  static targets = ["drawer", "button", "closeButton"]

  connect() {
    this.handleKeyDown = this.handleKeyDown.bind(this)
    document.addEventListener("keydown", this.handleKeyDown)
  }

  disconnect() {
    document.removeEventListener("keydown", this.handleKeyDown)
  }

  get isOpen() {
    return this.drawerTarget.classList.contains("translate-x-0")
  }

  handleKeyDown(event) {
    if (event.key === "Escape" && this.isOpen) {
      this.close()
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
    if (!this.hasButtonTarget) return

    this.drawerTarget.inert = false
    this.buttonTarget.setAttribute("aria-expanded", "true")
    if (this.hasCloseButtonTarget) this.closeButtonTarget.focus()
  }

  close() {
    const wasOpen = this.isOpen
    this.drawerTarget.classList.remove("translate-x-0")
    this.drawerTarget.classList.add("translate-x-full")
    if (!this.hasButtonTarget) return

    this.drawerTarget.inert = true
    this.buttonTarget.setAttribute("aria-expanded", "false")
    if (wasOpen) this.buttonTarget.focus()
  }
}
