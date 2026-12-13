# frozen_string_literal: true

# "Old Abairt": anyone can go back to the look from before the 2026 redesign,
# and come back again. The choice is a cookie on this browser, so it works
# signed in or not and records nothing about anyone; the redesign flag stays
# the switch for everyone.
#
#   POST   /classic_look  # use the old look on this browser
#   DELETE /classic_look  # back to the new one
class ClassicLooksController < ApplicationController
  COOKIE = :classic_look

  skip_after_action :verify_authorized

  def create
    cookies.permanent[COOKIE] = {value: "1", httponly: true, same_site: :lax, secure: Rails.env.production?}
    redirect_back fallback_location: home_path
  end

  def destroy
    cookies.delete(COOKIE)
    redirect_back fallback_location: home_path
  end
end
