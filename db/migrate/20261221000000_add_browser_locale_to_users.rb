# The language of the GM's own browser, for the TV's live updates when they
# haven't picked one (User#tv_locale).
class AddBrowserLocaleToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :browser_locale, :string
  end
end
