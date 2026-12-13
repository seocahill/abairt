import { Controller } from "@hotwired/stimulus"

// Keyboard for the admin inbox, so suggestions can be worked through without
// the mouse: Space plays the line, Enter uses the suggestion, K moves to the
// reason for keeping it, S skips to the next. Keys typed into a field are
// left alone, so Enter and Space still type in the reason box.
export default class extends Controller {
  static targets = ["play", "use", "reason", "skip"]

  connect() {
    this.onKey = this.onKey.bind(this)
    document.addEventListener("keydown", this.onKey)
  }

  disconnect() {
    document.removeEventListener("keydown", this.onKey)
  }

  onKey(event) {
    if (event.metaKey || event.ctrlKey || event.altKey) return
    if (event.target.closest("input, textarea, select, button, a, [contenteditable]")) return

    const actions = {
      " ": () => this.hasPlayTarget && this.playTarget.click(),
      Enter: () => this.hasUseTarget && this.useTarget.click(),
      k: () => this.hasReasonTarget && this.reasonTarget.focus(),
      s: () => this.hasSkipTarget && this.skipTarget.click()
    }
    const action = actions[event.key]
    if (!action) return
    event.preventDefault()
    action()
  }
}
