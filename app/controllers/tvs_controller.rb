# The TV screen, /watch/<username>: no sign-in, typed once on a smart TV's
# browser and left open. It follows the GM's game by itself (User#tv_game,
# broadcast over [user, :tv]): the join code while setting up, then the
# phase, who's still in and the latest announcement, then the result.
#
# Spoiler-free by construction: it renders only public events, public
# status and the roles the game's reveal setting has made public
# (tvs/_screen). The one rule's test checks every render.
class TvsController < ApplicationController
  layout "tv"

  def show
    @user = User.find_by!(username: params[:username].to_s.downcase)
    @game = @user.tv_game&.load_table
  end

  private

  # The TV speaks the GM's language.
  def page_locale
    User.find_by(username: params[:username].to_s.downcase)&.tv_locale
  end
end
