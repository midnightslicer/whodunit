import { Controller } from "@hotwired/stimulus"

// Deck builder for the setup screen's "Deal roles" card. The GM fills a
// deck of exactly one card per player: +/− steppers per role, a tray of
// card-back slots that take on each team's color, a "fill the rest"
// shortcut on the filler role, and a submit button that stays disabled
// ("N slots left" shows above it) until the deck is full — going over the
// player count is impossible from the UI. With the deck full, + on a
// special role swaps one filler card (Villager) for it.
//
// The number inputs still carry counts[key], so the server action is
// unchanged and re-checks the sum as a backstop. Without JS the form
// degrades to plain number inputs plus that server check.
export default class extends Controller {
  static targets = ["count", "slot", "meter", "status", "submit", "plus", "minus", "fill"]
  static values = {
    capacity: Number,
    suggested: Object,
    filler: String,
    fullLabel: String,
    slotsOneLabel: String,
    slotsOtherLabel: String
  }

  connect() {
    this.render()
  }

  // After a live refresh the table may be smaller than a half-built deck:
  // take the extra cards from the filler, or start from the suggestion.
  refreshed() {
    const extra = -this.remaining()
    if (extra > 0) {
      const filler = this.input(this.fillerValue)
      if (this.count(filler) < extra) return this.reset()
      filler.value = this.count(filler) - extra
    }
    this.render()
  }

  increment({ params: { key } }) {
    if (this.remaining() === 0 && key !== this.fillerValue) {
      const filler = this.input(this.fillerValue)
      if (this.count(filler) === 0) return
      filler.value = this.count(filler) - 1
    }
    this.adjust(key, 1)
  }

  decrement({ params: { key } }) {
    this.adjust(key, -1)
  }

  // One tap deals every remaining card to the filler role (Townsperson).
  fill() {
    const input = this.input(this.fillerValue)
    input.value = this.count(input) + this.remaining()
    this.render()
  }

  reset() {
    this.countTargets.forEach((input) => {
      input.value = this.suggestedValue[input.dataset.roleKey] || 0
    })
    this.render()
  }

  // Typing directly into a count clamps it so the deck can't go over.
  reflow({ target }) {
    const clamped = this.clamp(target, this.count(target))
    if (clamped !== this.count(target)) target.value = clamped
    this.render()
  }

  adjust(key, delta) {
    const input = this.input(key)
    input.value = this.clamp(input, this.count(input) + delta)
    this.render()
  }

  render() {
    const remaining = this.remaining()
    const full = remaining === 0

    this.paintTray()
    this.meterTarget.textContent = `${this.total()} / ${this.capacityValue}`
    this.statusTarget.textContent = full ? this.fullLabelValue : this.slotsLabel(remaining)
    this.statusTarget.classList.toggle("is-full", full)

    this.submitTarget.disabled = !full
    const fillers = this.count(this.input(this.fillerValue))
    this.plusTargets.forEach((button) => {
      const isFiller = button.dataset.deckBuilderKeyParam === this.fillerValue
      button.disabled = full && (isFiller || fillers === 0)
    })
    this.fillTargets.forEach((button) => (button.disabled = full))
    this.minusTargets.forEach((button) => {
      button.disabled = this.count(this.input(button.dataset.deckBuilderKeyParam)) === 0
    })
    this.countTargets.forEach((input) => {
      input.closest(".deck-role").classList.toggle("is-zero", this.count(input) === 0)
    })
  }

  // Repaints the persistent slot chips in registry order: counted cards
  // first (colored by team), leftovers stay empty. Keeping the same DOM
  // nodes lets the color changes transition.
  paintTray() {
    const deck = []
    this.countTargets.forEach((input) => {
      for (let i = 0; i < this.count(input); i++) deck.push(input)
    })
    this.slotTargets.forEach((slot, index) => {
      const card = deck[index]
      slot.className = card ? `deck-slot is-filled team-${card.dataset.team}` : "deck-slot"
      slot.title = card ? card.dataset.roleName : ""
    })
  }

  clamp(input, desired) {
    const others = this.total() - this.count(input)
    return Math.max(0, Math.min(desired, this.capacityValue - others))
  }

  slotsLabel(count) {
    if (count === 1) return this.slotsOneLabelValue
    return this.slotsOtherLabelValue.replace("%{count}", count)
  }

  input(key) {
    return this.countTargets.find((input) => input.dataset.roleKey === key)
  }

  count(input) {
    return Math.max(0, parseInt(input.value, 10) || 0)
  }

  total() {
    return this.countTargets.reduce((sum, input) => sum + this.count(input), 0)
  }

  remaining() {
    return this.capacityValue - this.total()
  }
}
