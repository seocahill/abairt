# Registers the flag, switched off, so it shows in the /flipper list.
class AddF315CompactPlayerFlag < ActiveRecord::Migration[8.1]
  def up
    Flipper.add(:f315_compact_player)
  end

  def down
    Flipper.remove(:f315_compact_player)
  end
end
