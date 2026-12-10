import { Controller } from "@hotwired/stimulus"

// "Select all" for a form whose checkboxes sit elsewhere on the page and join
// it through their form= attribute (the assistant's suggestions on a review
// page). Ticks every one, or clears them all when every one is ticked already.
export default class extends Controller {
  toggle() {
    const boxes = [...document.querySelectorAll(`input[type=checkbox][form="${this.element.id}"]`)]
    const tick = !boxes.every((box) => box.checked)
    boxes.forEach((box) => { box.checked = tick })
  }
}
