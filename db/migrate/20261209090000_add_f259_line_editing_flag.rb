# Registers the flag, switched off, so it shows in the /flipper list.
class AddF259LineEditingFlag < ActiveRecord::Migration[8.1]
  def up
    Flipper.add(:f259_line_editing)
  end

  def down
    Flipper.remove(:f259_line_editing)
  end
end
