# frozen_string_literal: true

# What Abairt is, who makes it, where the recordings come from, and the
# questions people ask (flag redesign). In the old look the home page still
# carries all of this, so the about page sends people there.
class AboutController < ApplicationController
  skip_after_action :verify_authorized

  def show
    return redirect_to home_path(anchor: "faq") unless redesign?

    @stats = CollectionStats.current
  end
end
