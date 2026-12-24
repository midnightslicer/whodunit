class ApplicationController < ActionController::Base
  # The oldest browsers the app works in: color-mix() (Safari 16.2, Chrome
  # 111, Firefox 113), :has() (Firefox 121) and canvas roundRect (Safari 16).
  # Rails's :modern (Safari 17.2+) shut out every iPhone 8/X and older iPad,
  # which can't go past iOS 16. Smart-TV browsers lag too. Popovers (Safari
  # 17, Firefox 125) degrade to an open box (hearth.css).
  SUPPORTED_BROWSERS = { safari: 16.4, chrome: 111, firefox: 121, opera: 97, ie: false }.freeze
  allow_browser versions: SUPPORTED_BROWSERS

  # Until the first account exists, every page leads to /setup.
  include HearthAuth::SetupGate

  before_action :set_current_context
  around_action :batch_live_updates
  around_action :switch_locale
  around_action :use_browser_time_zone

  helper_method :app_name

  private

  def set_current_context
    Current.user = current_user
  end

  def batch_live_updates(&) = LiveUpdates.batch(&)

  def app_name
    AppSettings.app_name
  end

  # English or Spanish: the GM's choice on their account page, else the
  # browser's. Pages without sign-in (the TV, players' phones) say which
  # GM's language they follow by overriding page_locale.
  def switch_locale(&)
    I18n.with_locale(page_locale || browser_locale || I18n.default_locale, &)
  end

  # Reads who's signed in from the session without current_user, which
  # would run Devise's password check early on the sign-in form and skip
  # two-step verification (see skip_before_password_sign_in).
  def page_locale
    warden.user(:user)&.locale.presence
  end

  def browser_locale
    request.env["HTTP_ACCEPT_LANGUAGE"].to_s.split(",").filter_map { |entry| entry[/\A\s*([a-zA-Z]{2})/, 1]&.downcase&.to_sym }
      .find { |locale| I18n.available_locales.include?(locale) }
  end

  # Dates (and "Saturday night" for a new game) follow the viewer's clock,
  # from the `tz` cookie application.js sets, else UTC.
  def use_browser_time_zone(&)
    Time.use_zone(browser_time_zone || Time.zone_default, &)
  end

  def browser_time_zone
    ActiveSupport::TimeZone[cookies[:tz].to_s] if cookies[:tz].present?
  rescue ArgumentError, TZInfo::InvalidTimezoneIdentifier
    nil
  end

  # Not there, or not yours to see: the 404 page (public/404.html) for a
  # browser, a bare 404 for anything else (fetch, Turbo Stream, JSON).
  # Someone else's game gets this too, never a 403.
  def not_found
    if request.format == :html # not html?, which a Turbo Stream request also passes
      render file: Rails.public_path.join("404.html"), status: :not_found, layout: false, content_type: "text/html"
    else
      head :not_found
    end
  end

  def require_admin!
    head :forbidden unless current_user&.admin?
  end
end
