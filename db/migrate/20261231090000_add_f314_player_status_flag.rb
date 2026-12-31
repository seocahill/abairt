# Registers the flag, switched off, so it shows in the /flipper list.
class AddF314PlayerStatusFlag < ActiveRecord::Migration[8.1]
  def up
    Flipper.add(:f314_player_status)
  end

  def down
    Flipper.remove(:f314_player_status)
  end
end
