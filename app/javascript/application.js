// Entry point for the build script in your package.json
import { Turbo } from "@hotwired/turbo-rails"
import "./controllers"
import { confirmWithDialog } from "./lib/confirm"

// Tell the server which time zone this browser is in, so a game made on
// Saturday evening is "Saturday night" (ApplicationController).
try {
  const zone = Intl.DateTimeFormat().resolvedOptions().timeZone
  if (zone) document.cookie = `tz=${encodeURIComponent(zone)}; path=/; max-age=31536000; samesite=lax`
} catch {}

// Every data-turbo-confirm asks in the app's own dialog (lib/confirm.js).
Turbo.config.forms.confirm = confirmWithDialog

// On a visit to a page seen before, Turbo paints its cached copy at once
// (the preview: phones never prefetch, so this is what makes a tap feel
// instant) and then the fresh page. Replacing the preview would play every
// entrance animation a second time, a jitter; morphing the fresh page into
// it keeps the elements, so they animate once and only what changed updates.
let previewShown = false
document.addEventListener("turbo:visit", () => { previewShown = false })
document.addEventListener("turbo:before-render", (event) => {
  const isPreview = document.documentElement.hasAttribute("data-turbo-preview")
  if (!isPreview && previewShown && event.detail.renderMethod === "replace") {
    event.detail.render = (currentBody, newBody) => {
      Turbo.morphBodyElements(currentBody, newBody)
      keepPermanentElementsSingle(currentBody)
    }
  }
  previewShown = isPreview
})

// Turbo still wraps a custom render in its keep-permanent-elements step: it
// swaps each data-turbo-permanent element (the confirm dialog) in the new page for a
// placeholder, and afterwards leaves a copy where the original was and moves
// the original into the placeholder. A replace throws the old page away, copy
// and all; a morph keeps the old page, so the copy would stay, and every such
// visit would add another copy. Take the original out of its old spot
// (the morph leaves it there) so there's nothing to copy; Turbo then puts it
// back in at its placeholder.
function keepPermanentElementsSingle(body) {
  for (const placeholder of body.querySelectorAll("meta[name=turbo-permanent-placeholder][content]")) {
    document.getElementById(placeholder.content)?.remove()
  }
}

// Signed out (the sign-in page after "Sign out", say): forget every page
// Turbo kept. Otherwise Back would paint the last person's games, every role
// in them, from memory without asking the server. Players' phones are
// signed out too, so a card never lingers in the cache of a phone passed
// round the table. With the cache empty, Back asks the server.
document.addEventListener("turbo:load", () => {
  if (!document.body.hasAttribute("data-signed-in")) Turbo.cache.clear()
})
