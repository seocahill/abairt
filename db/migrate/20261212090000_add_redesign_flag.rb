# Registers the flag and switches it on: the 2026 redesign is the default
# look. Anyone can go back with "Old Abairt" (ClassicLooksController);
# disabling the flag in /flipper puts everyone back on the old look.
class AddRedesignFlag < ActiveRecord::Migration[8.1]
  def up
    Flipper.add(:redesign)
    Flipper.enable(:redesign)
  end

  def down
    Flipper.remove(:redesign)
  end
end
