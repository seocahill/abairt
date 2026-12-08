# Registers the flag, switched off, so it shows in the /flipper list.
class AddF258A11yBasicsFlag < ActiveRecord::Migration[8.1]
  def up
    Flipper.add(:f258_a11y_basics)
  end

  def down
    Flipper.remove(:f258_a11y_basics)
  end
end
