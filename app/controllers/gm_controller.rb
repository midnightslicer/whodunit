# Every page for running a game: signed in, and only your own games. Someone
# else's game is a 404 (current_user.games.find), never a 403.
class GmController < ApplicationController
  before_action :authenticate_user!
  before_action :remember_browser_locale

  private

  # Live updates to the TV are drawn without the GM's browser to ask, so
  # "the same as this browser" is kept for them (User#tv_locale).
  def remember_browser_locale
    return if current_user.locale.present? || current_user.browser_locale == I18n.locale.to_s

    current_user.update_column(:browser_locale, I18n.locale.to_s)
  end
end
