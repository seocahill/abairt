# Registers the flag, switched off, so it shows in the /flipper list.
class AddF313FollowAlongFlag < ActiveRecord::Migration[8.1]
  def up
    Flipper.add(:f313_follow_along)
  end

  def down
    Flipper.remove(:f313_follow_along)
  end
end
