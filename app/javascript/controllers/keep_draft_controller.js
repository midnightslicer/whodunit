import { Controller } from "@hotwired/stimulus"

// On <body> (layouts/application), so it covers every form field. Pages that
// refresh by morphing (every minute, and on every live update) set each
// field back to what the server rendered, wiping anything half typed: Turbo
// deliberately doesn't spare the focused field (hotwired/turbo#1199). A
// field that differs from what it was rendered with, and from what the
// refresh brings, is an unsaved draft, so the refresh leaves it alone.
// Sending its form counts as saving it, so whatever the server renders after
// (a note cleared by a place chip, a box emptied for the next entry) shows.
export default class extends Controller {
  keep(event) {
    const field = event.target
    const incoming = event.detail.newElement
    // An open dialog (cropping a photo) is something half done too. The
    // roles cheatsheet is only for reading, so it updates while open.
    if (incoming && field instanceof HTMLDialogElement && field.open && !isCheatsheet(field)) {
      event.preventDefault()
      return
    }
    // No incoming element: the field is gone from the page, so let it go.
    if (incoming && edited(field) && !matches(field, incoming)) event.preventDefault()
  }

  // The server renders every <details> closed, so a refresh would shut what
  // the person has open (a ballot, "More" on a player's card). The small
  // menus are left out: using one is meant to close it.
  keepOpen(event) {
    const { target, detail } = event
    if ((target instanceof HTMLDetailsElement || isCheatsheet(target)) && detail.attributeName === "open" &&
        detail.mutationType === "remove" && !target.matches("[data-controller~=menu]")) event.preventDefault()
  }

  // Morphing a <select> updates its options' `selected` attributes but not
  // what the select shows, so a refreshed page could still say "No role
  // yet" after the server dealt one. Once a select has been morphed (it
  // wasn't a kept draft), show what the server rendered.
  morphed(event) {
    const el = event.target
    if (!(el instanceof HTMLSelectElement)) return
    for (const option of el.options) option.selected = option.defaultSelected
  }

  sent(event) {
    for (const field of event.target.elements) settle(field)
  }
}

const isCheatsheet = (el) => el.matches?.("dialog[data-controller~=cheatsheet]")
const isField = (el) => el instanceof HTMLInputElement || el instanceof HTMLTextAreaElement || el instanceof HTMLSelectElement
const isToggle = (el) => el instanceof HTMLInputElement && (el.type === "checkbox" || el.type === "radio")

function edited(el) {
  if (!isField(el) || el.type === "hidden" || el.type === "file") return false
  if (isToggle(el)) return el.checked !== el.defaultChecked
  if (el instanceof HTMLSelectElement) return el.multiple
    ? [...el.options].some((o) => o.selected !== o.defaultSelected)
    : el.value !== renderedValue(el)
  return el.value !== el.defaultValue
}

// What a single select showed when rendered: the option marked selected,
// or, with none marked, the first one (which the browser picks itself; it
// isn't a choice the person made).
function renderedValue(select) {
  const marked = [...select.options].filter((o) => o.defaultSelected).pop()
  return (marked || select.options[0])?.value ?? ""
}

// The refresh would put the field where the person already has it.
function matches(el, incoming) {
  if (incoming.tagName !== el.tagName) return false
  if (isToggle(el)) return el.checked === incoming.hasAttribute("checked")
  return el.value === incoming.value
}

function settle(el) {
  if (!isField(el) || el.type === "file") return
  if (isToggle(el)) el.defaultChecked = el.checked
  else if (el instanceof HTMLSelectElement) for (const o of el.options) o.defaultSelected = o.selected
  else el.defaultValue = el.value
}
