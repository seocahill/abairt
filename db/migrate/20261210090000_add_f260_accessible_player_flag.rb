# Registers the flag, switched off, so it shows in the /flipper list.
class AddF260AccessiblePlayerFlag < ActiveRecord::Migration[8.1]
  def up
    Flipper.add(:f260_accessible_player)
  end

  def down
    Flipper.remove(:f260_accessible_player)
  end
end
