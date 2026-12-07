# frozen_string_literal: true

# Places are shared reference data behind the map and speaker pages, so only an
# admin changes them (the admin locations pages and the MCP assistant).
class LocationPolicy < ApplicationPolicy
  def create?
    user&.admin? == true
  end

  def update?
    user&.admin? == true
  end
end
