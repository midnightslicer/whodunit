# /play looks up the phone's seat by its claim alone, in any game: without
# this it read every player there has ever been.
class AddClaimDigestIndexToPlayers < ActiveRecord::Migration[8.1]
  def change
    add_index :players, :claim_digest
  end
end
