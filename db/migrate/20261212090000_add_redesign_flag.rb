# Registers the flag, switched off, so it shows in the /flipper list.
class AddRedesignFlag < ActiveRecord::Migration[8.1]
  def up
    Flipper.add(:redesign)
  end

  def down
    Flipper.remove(:redesign)
  end
end
