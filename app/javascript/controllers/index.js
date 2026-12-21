// Register every Stimulus controller here (esbuild bundles this file; there
// is no import map, so new controllers must be added by hand).

import { application } from "./application"

import ColorPickerController from "./color_picker_controller"
application.register("color-picker", ColorPickerController)

import ClipboardController from "./clipboard_controller"
application.register("clipboard", ClipboardController)

import MenuController from "./menu_controller"
application.register("menu", MenuController)

import ToastController from "./toast_controller"
application.register("toast", ToastController)

import PhotoUploadController from "./photo_upload_controller"
application.register("photo-upload", PhotoUploadController)

// passkey-login, passkey-register and passkey-signup, from the hearth_auth gem.
import { registerHearthAuth } from "hearth_auth"
registerHearthAuth(application)

import TabBarController from "./tab_bar_controller"
application.register("tab-bar", TabBarController)

import KeepDraftController from "./keep_draft_controller"
application.register("keep-draft", KeepDraftController)

import ChangelogController from "./changelog_controller"
application.register("changelog", ChangelogController)

import SortableController from "./sortable_controller"
application.register("sortable", SortableController)

import SeatTapController from "./seat_tap_controller"
application.register("seat-tap", SeatTapController)

import DeckBuilderController from "./deck_builder_controller"
application.register("deck-builder", DeckBuilderController)

import VoteTallyController from "./vote_tally_controller"
application.register("vote-tally", VoteTallyController)

import TvFitController from "./tv_fit_controller"
application.register("tv-fit", TvFitController)

import RoleCardController from "./role_card_controller"
application.register("role-card", RoleCardController)

import ResyncController from "./resync_controller"
application.register("resync", ResyncController)

import AutoSubmitController from "./auto_submit_controller"
application.register("auto-submit", AutoSubmitController)

import CheatsheetController from "./cheatsheet_controller"
application.register("cheatsheet", CheatsheetController)
