import { Controller } from "@hotwired/stimulus"

// The voting screen. Each ballot is a picker: a button showing the vote so
// far that opens a grid of faces (radios named ballots[<voter id>], "" for
// Skip). Picking one closes it, shows the choice on the button, and moves
// on to the next voter so the GM can go round the table.
//
// The running tally underneath, "Sam 3 · Skip 5", and what that means, is
// counted the way VoteResolver will: Skip (and any empty ballot) is counted
// like a candidate, the top name goes out only with more votes than Skip,
// and a tie at the top (Skip included) means no one does. A Mayor's decree overrides it
// all. Just a preview: the server decides.
export default class extends Controller {
  static targets = ["row", "picker", "current", "decree", "summary"]
  static values = { skip: String, out: String, nobody: String, tie: String, empty: String, decree: String }

  // Also runs again when a refresh moves the form (a banner appearing above
  // it), so it puts the picks back too.
  connect() { this.refreshed() }

  // A live refresh (a phone joining mid-vote) keeps the picks (keep_draft)
  // but redraws the buttons and the tally as the server knows them: every
  // ballot on Skip. Show the picks again.
  refreshed() {
    for (const input of this.element.querySelectorAll(".ballot-row input[type=radio]:checked")) {
      if (!input.defaultChecked) this.showChoice(input)
    }
    this.update()
  }

  // A tile was chosen. Arrow keys also move between radios (and fire this),
  // so only a pointer pick closes the picker; the keyboard closes it with
  // Enter or Escape (key below).
  pick(event) {
    const input = event.target
    this.showChoice(input)
    this.update()
    if (event.detail !== 0 || event.pointerType) this.finish(input, true)
  }

  key(event) {
    const picker = event.currentTarget
    if (!picker.open) return
    if (event.key === "Escape") {
      event.preventDefault()
      picker.open = false
      picker.querySelector("summary").focus()
    } else if (event.key === "Enter" && event.target.matches("input[type=radio]")) {
      // Enter on a radio would send the whole vote; here it means "that one".
      event.preventDefault()
      this.finish(event.target, true)
    }
  }

  // Close this ballot and bring the next voter's into view, focused.
  finish(input, advance) {
    const picker = input.closest("details")
    picker.open = false
    const index = this.pickerTargets.indexOf(picker)
    const next = advance && this.pickerTargets[index + 1]
    const target = (next || picker).querySelector("summary")
    target.focus({ preventScroll: true })
    target.closest(".ballot-row").scrollIntoView({ block: "nearest", behavior: this.motion })
  }

  // Copy the chosen tile's face and name onto the ballot's button.
  showChoice(input) {
    const row = input.closest(".ballot-row")
    const current = this.currentTargets.find((el) => row.contains(el))
    const tile = input.closest(".target-tile")
    const avatar = tile.querySelector(".person-avatar").cloneNode(true)
    const name = document.createElement("span")
    name.className = "ballot-current-name"
    // A vote for yourself says so, in the server's words: "Sam (themselves)".
    name.textContent = input.dataset.label || input.dataset.name || this.skipValue
    current.replaceChildren(avatar, name)
  }

  update() {
    const counts = new Map()
    let skips = 0
    for (const row of this.rowTargets) {
      const name = this.choiceIn(row)
      if (!name) { skips++; continue }
      counts.set(name, (counts.get(name) || 0) + 1)
    }

    const ranked = [...counts.entries()].sort((a, b) => b[1] - a[1])
    const parts = ranked.map(([name, count]) => `${name} ${count}`)
    parts.push(`${this.skipValue} ${skips}`)

    let outcome
    const decree = this.decreeTargets.find((box) => box.checked)
    const decreeRow = decree && this.rowTargets.find((row) => row.dataset.voter === decree.dataset.voter)
    const decreed = decreeRow && this.choiceIn(decreeRow)
    if (decreed) {
      outcome = this.decreeValue.replace("%{name}", decreed)
    } else if (ranked.length === 0) {
      outcome = this.emptyValue
    } else {
      const top = ranked[0][1]
      const leaders = ranked.filter(([, count]) => count === top).map(([name]) => name)
      if (skips === top) leaders.push(this.skipValue)
      if (skips > top) outcome = this.nobodyValue
      else if (leaders.length > 1) outcome = this.tieValue.replace("%{names}", this.list(leaders))
      else outcome = this.outValue.replace("%{name}", leaders[0])
    }
    this.summaryTarget.textContent = `${parts.join(" · ")}. ${outcome}`
  }

  // "Sam and Skip", "Sam, Alex and Skip", in the page's language.
  list(names) {
    try {
      return new Intl.ListFormat(document.documentElement.lang || undefined, { type: "conjunction" }).format(names)
    } catch {
      return names.join(", ")
    }
  }

  // The name this row's ballot is for, or null for Skip.
  choiceIn(row) {
    const checked = row.querySelector("input[type=radio]:checked")
    return (checked && checked.value !== "" && checked.dataset.name) || null
  }

  get motion() {
    return window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth"
  }
}
