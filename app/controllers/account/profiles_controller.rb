module Account
  # The account page: profile, sign-in methods (password, passkeys) and
  # two-step verification, for everyone.
  class ProfilesController < BaseController
    before_action :load_account_page

    def show
    end

    def update
      if ProfileUpdate.new(@user, params: params).save
        redirect_to account_root_path, notice: t("account.profile.saved")
      else
        render :show, status: :unprocessable_content
      end
    end
  end
end
