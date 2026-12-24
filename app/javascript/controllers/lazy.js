// Controllers only some pages use, fetched when a page first has one, so a
// player's phone doesn't download the GM's drag and drop. Each import() is a
// file of its own (esbuild --splitting), kept by the browser like the rest;
// pages that will need one say so with script_preload_tag (AssetsHelper), so
// it arrives alongside this.
const GROUPS = [
  {
    names: ["sortable", "seat-tap", "deck-builder", "vote-tally"],
    load: () => import("../bundles/table")
  },
  {
    names: ["passkey-login", "passkey-register", "passkey-signup", "passkey-hint", "color-picker", "clipboard"],
    load: () => import("../bundles/account")
  },
  {
    names: ["photo-upload"],
    load: () => import("../bundles/photo")
  }
]

export function registerLazily(application) {
  const check = () => {
    for (const group of GROUPS) {
      if (group.loading || !group.names.some((name) => document.querySelector(`[data-controller~="${name}"]`))) continue
      group.loading = group.load().then(
        ({ register }) => register(application),
        (error) => {
          group.loading = null // tried again on the next page
          console.warn("Couldn't load part of the app", error)
        }
      )
    }
  }
  check()
  // Every page change and live refresh; turbo:load also follows the first page.
  document.addEventListener("turbo:load", check)
  document.addEventListener("turbo:render", check)
}
