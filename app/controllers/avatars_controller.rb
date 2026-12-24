# GET /avatars/:user_id/:version: a GM's own profile photo, for them and for
# admins (the people list). Anyone else gets a 404. The address changes with
# the photo (SmallPhoto's avatar_version), so the browser keeps it for a year
# without asking again. Private: Cloudflare and other shared caches never
# keep it. Players' photos are PlayerPhotosController's.
class AvatarsController < ApplicationController
  before_action :authenticate_user!

  def show
    people = current_user.admin? ? User.all : User.where(id: current_user.id)
    person = people.find_by(id: params[:user_id])
    return not_found unless person && person.avatar_version == params[:version]

    photo = person.avatar.download
    expires_in 1.year, public: false, immutable: true
    send_data photo, type: person.avatar.content_type, disposition: "inline"
  rescue ActiveStorage::FileNotFoundError # a backup restored without it
    not_found
  end
end
