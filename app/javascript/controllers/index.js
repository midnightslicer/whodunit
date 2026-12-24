// Register every Stimulus controller here (esbuild bundles this file; there
// is no import map, so new controllers must be added by hand). Ones only a
// page or two use go in app/javascript/bundles instead (see lazy.js).

import { application } from "./application"

import MenuController from "./menu_controller"
application.register("menu", MenuController)

import ToastController from "./toast_controller"
application.register("toast", ToastController)

import TabBarController from "./tab_bar_controller"
application.register("tab-bar", TabBarController)

import KeepDraftController from "./keep_draft_controller"
application.register("keep-draft", KeepDraftController)

import ChangelogController from "./changelog_controller"
application.register("changelog", ChangelogController)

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

import { registerLazily } from "./lazy"
registerLazily(application)
