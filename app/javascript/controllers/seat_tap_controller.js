import { Controller } from "@hotwired/stimulus"

// Seat order on a phone, without dragging (which fights scrolling): tap
// "Tap in seat order", then tap each person going round the table. Each
// tap gives them the next seat; tapping someone again takes them back out.
// Once everyone has a seat, or on "Save seat order", the order is sent
// (order[] in tapped order; anyone not tapped keeps their place after).
export default class extends Controller {
  static targets = ["tools", "startButton", "bar", "prompt", "form", "list", "item", "number"]

  connect() {
    this.order ||= [] // a refresh that moves the list connects it again, mid-tap
    this.onSubmit = () => {
      this.fill()
      this.tapping = false
    }
    if (this.hasFormTarget) this.formTarget.addEventListener("submit", this.onSubmit)
    this.refreshed()
  }

  disconnect() {
    if (this.hasFormTarget) this.formTarget.removeEventListener("submit", this.onSubmit)
  }

  start() {
    this.order = []
    this.tapping = true
    this.show()
    const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    this.barTarget.scrollIntoView({ block: "nearest", behavior: reducedMotion ? "auto" : "smooth" })
  }

  show() {
    this.element.classList.add("is-tapping")
    this.barTarget.hidden = false
    this.toolsTarget.hidden = true
    this.render()
  }

  // A live refresh (someone joining from their phone) redraws the list as
  // the server knows it. Carry on tapping where the GM was, with whoever is
  // at the table now.
  refreshed() {
    if (!this.tapping) return
    const here = this.itemTargets.map((item) => item.dataset.id)
    this.order = this.order.filter((id) => here.includes(id))
    this.show()
  }

  cancel() {
    this.order = []
    this.tapping = false
    this.element.classList.remove("is-tapping")
    this.barTarget.hidden = true
    this.toolsTarget.hidden = false
    this.itemTargets.forEach((item, index) => {
      item.classList.remove("is-picked")
      this.numberFor(item).textContent = item.dataset.seat || index + 1
    })
  }

  // A tap on a row while tapping.
  pick(event) {
    if (!this.element.classList.contains("is-tapping")) return
    event.preventDefault()
    const id = event.currentTarget.dataset.id
    const at = this.order.indexOf(id)
    if (at === -1) this.order.push(id)
    else this.order.splice(at, 1)
    this.render()
    if (this.order.length === this.itemTargets.length) this.formTarget.requestSubmit()
  }

  render() {
    this.itemTargets.forEach((item) => {
      if (!item.dataset.seat) item.dataset.seat = this.numberFor(item).textContent.trim()
      const at = this.order.indexOf(item.dataset.id)
      item.classList.toggle("is-picked", at !== -1)
      this.numberFor(item).textContent = at === -1 ? "" : at + 1
    })
    const prompt = this.promptTarget
    prompt.textContent = this.order.length === 0
      ? prompt.dataset.first
      : prompt.dataset.next.replace("%{seat}", this.order.length + 1)
  }

  // Before the form goes: the tapped order, then everyone else as they were.
  fill() {
    this.formTarget.querySelectorAll("input[name='order[]']").forEach((input) => input.remove())
    const rest = this.itemTargets.map((item) => item.dataset.id).filter((id) => !this.order.includes(id))
    for (const id of [...this.order, ...rest]) {
      const input = document.createElement("input")
      input.type = "hidden"
      input.name = "order[]"
      input.value = id
      this.formTarget.appendChild(input)
    }
  }

  numberFor(item) {
    return item.querySelector("[data-seat-tap-target='number']")
  }
}
