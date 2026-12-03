# frozen_string_literal: true

# /up for the Swarm health check (#231). It skips ApplicationController so no
# session, sign-in or authorization runs; see HealthCheck for what it checks.
class HealthController < ActionController::Base # standard:disable Rails/ApplicationController
  rescue_from(Exception) { render_down }

  def show
    HealthCheck.call
    render_up
  end

  private

  def render_up
    render html: html_status(color: "green")
  end

  def render_down
    render html: html_status(color: "red"), status: 500
  end

  def html_status(color:)
    %(<!DOCTYPE html><html><body style="background-color: #{color}"></body></html>).html_safe
  end
end
