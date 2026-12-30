import { Controller } from "@hotwired/stimulus"

// Read along / Focus on the recording page (flag redesign). Focus is pure CSS
// (app/assets/stylesheets/redesign.css.erb): this only adds .rd-focus to the
// page and marks which button is pressed, so playback carries on untouched.
// F toggles it, Escape leaves it. Nothing is stored: every visit starts in
// read along. Each change is announced as rd-mode:change, so the player can
// follow the playing line in Focus (f313).
export default class extends Controller {
  static targets = ["read", "focus"]

  connect() {
    this.onKey = this.onKey.bind(this)
    document.addEventListener("keydown", this.onKey)
    this.render(false)
  }

  disconnect() {
    document.removeEventListener("keydown", this.onKey)
  }

  read() {
    this.render(false)
  }

  focus() {
    this.render(true)
  }

  onKey(event) {
    if (event.target.closest("input, textarea, select, [contenteditable]")) return
    if (event.key === "f" && !event.metaKey && !event.ctrlKey && !event.altKey) {
      event.preventDefault()
      this.render(!this.element.classList.contains("rd-focus"))
    } else if (event.key === "Escape" && this.element.classList.contains("rd-focus")) {
      this.render(false)
    }
  }

  render(focused) {
    this.element.classList.toggle("rd-focus", focused)
    if (this.hasReadTarget) this.readTarget.setAttribute("aria-pressed", String(!focused))
    if (this.hasFocusTarget) this.focusTarget.setAttribute("aria-pressed", String(focused))
    const active = this.element.querySelector(".waveform-active-entry")
    if (focused && active) active.scrollIntoView({ block: "center" })
    this.dispatch("change", { detail: { focused } })
  }
}
