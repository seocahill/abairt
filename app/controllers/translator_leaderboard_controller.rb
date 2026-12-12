# frozen_string_literal: true

class TranslatorLeaderboardController < ApplicationController
  skip_after_action :verify_authorized

  def index
    @translators = User.ranked_translators
  end

  def show
    @translator = User.find(params[:id])
    @pagy, @entries = pagy(
      DictionaryEntry.where(translator: @translator).includes(:voice_recording, :speaker, :owner).order(created_at: :desc),
      limit: PAGE_SIZE
    )
  end
end