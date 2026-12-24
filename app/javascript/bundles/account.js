// Signing in and the account page (controllers/lazy.js): passkey-login,
// passkey-register, passkey-signup and passkey-hint come from the
// hearth_auth gem.
import { registerHearthAuth } from "hearth_auth"
import ClipboardController from "../controllers/clipboard_controller"
import ColorPickerController from "../controllers/color_picker_controller"

export function register(application) {
  registerHearthAuth(application)
  application.register("color-picker", ColorPickerController)
  application.register("clipboard", ClipboardController)
}
