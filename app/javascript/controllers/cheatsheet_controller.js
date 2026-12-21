import { Controller } from "@hotwired/stimulus"

// The roles cheatsheet (games/_cheatsheet): opens from anything with
// data-cheatsheet-open, closes with its button, Escape or a tap outside. It
// lies over the page, so whatever is half done underneath stays as it was;
// live refreshes update it and leave it open (keep_draft_controller).
export default class extends Controller {
  openFrom(event) {
    if (event.target.closest("[data-cheatsheet-open]") && !this.element.open) this.element.showModal()
  }

  // A tap on the backdrop lands on the dialog itself, outside its box.
  backdrop(event) {
    if (event.target !== this.element) return
    const box = this.element.getBoundingClientRect()
    const inside = event.clientX >= box.left && event.clientX <= box.right && event.clientY >= box.top && event.clientY <= box.bottom
    if (!inside) this.close()
  }

  close() {
    if (this.element.open) this.element.close()
  }
}
