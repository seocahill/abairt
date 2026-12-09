import { Controller } from "@hotwired/stimulus"

// The row whose "Edit" button should take focus when it reconnects after a
// save: Turbo Streams replace the whole row, so the old controller is gone by
// the time the new markup is on the page.
let pendingFocus = null

export default class extends Controller {
  static targets = ["display", "form", "button", "errors"]
  static values = { editing: Boolean, focusKey: String }

  connect() {
    this.editingValue = false
    this.restoreFocus()
  }

  edit(event) {
    event.preventDefault()
    this.editingValue = true
    this.updateDisplay()
  }

  cancel(event) {
    event.preventDefault()
    this.close()
    this.resetForm()
  }

  close() {
    this.editingValue = false
    this.updateDisplay()
    this.clearErrors()
    if (this.hasButtonTarget) this.buttonTarget.focus()
  }

  updateDisplay() {
    if (this.hasDisplayTarget) this.displayTarget.classList.toggle("hidden", this.editingValue)
    this.formTarget.classList.toggle("hidden", !this.editingValue)
    if (this.hasButtonTarget) this.buttonTarget.setAttribute("aria-expanded", String(this.editingValue))
    if (this.editingValue) this.focusFirstField()
  }

  focusFirstField() {
    const firstInput = this.formTarget.querySelector("input:not([type=hidden]):not([type=submit]), textarea")
    if (firstInput) firstInput.focus()
  }

  resetForm() {
    const form = this.formTarget.querySelector("form")
    if (form) form.reset()
  }

  clearErrors() {
    if (this.hasErrorsTarget) this.errorsTarget.replaceChildren()
  }

  submitEnd(event) {
    // Confirm and Deconfirm live in the same row; only this line's edit form counts.
    if (this.hasFocusKeyValue && !this.formTarget.contains(event.target)) return
    if (event.detail.success === false) {
      // Keep the form open; a 422 brings the server's own message into the errors target.
      if (this.hasButtonTarget) {
        if (event.detail.fetchResponse?.statusCode !== 422) this.showError("Not saved. Please try again.")
        this.focusFirstField()
      }
      return
    }
    if (this.hasFocusKeyValue) pendingFocus = { key: this.focusKeyValue, until: Date.now() + 5000 }
    this.close()
  }

  restoreFocus() {
    if (!pendingFocus || pendingFocus.key !== this.focusKeyValue) return
    if (this.hasButtonTarget && Date.now() <= pendingFocus.until) this.buttonTarget.focus()
    pendingFocus = null
  }

  showError(message) {
    if (!this.hasErrorsTarget) return
    const p = document.createElement("p")
    p.className = "mt-1 text-sm text-red-600"
    p.textContent = message
    this.errorsTarget.replaceChildren(p)
  }
}
