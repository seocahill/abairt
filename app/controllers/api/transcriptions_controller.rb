# frozen_string_literal: true

module Api
  class TranscriptionsController < BaseController
    include HasScope
    include Pagy::Method

    DEFAULT_PER_PAGE = 50
    MAX_PER_PAGE = 100

    rate_limit to: 100, within: 1.hour, by: -> { current_api_user&.id || request.remote_ip }

    has_scope :updated_since do |controller, scope, value|
      timestamp = Time.parse(value)
      scope.updated_since(timestamp)
    rescue ArgumentError, TypeError
      scope
    end

    # Searching for recordings of a word or phrase, e.g. from the Mayo Irish course.
    has_scope(:q) { |_controller, scope, value| scope.matching_irish(value) }
    has_scope(:mayo, type: :boolean) { |_controller, scope| scope.mayo_dialect }
    has_scope(:has_audio, type: :boolean) { |_controller, scope| scope.has_recording }

    def index
      entries = apply_scopes(DictionaryEntry.active.confirmed_accuracy)
        .with_attached_media
        .includes(:speaker, :voice_recording)
        .order(updated_at: :desc)

      @pagy, @entries = pagy(entries, limit: per_page)

      render_with_attribution({
        entries: Api::TranscriptionSerializer.new(@entries, params: link_params).serializable_hash,
        pagination: {
          page: @pagy.page,
          per_page: @pagy.limit,
          total: @pagy.count
        }
      })
    end

    def show
      entry = DictionaryEntry.active.confirmed_accuracy.with_attached_media.find(params[:id])
      render_with_attribution(Api::TranscriptionSerializer.new(entry, params: link_params).serializable_hash)
    rescue ActiveRecord::RecordNotFound
      render json: { error: 'Not found' }, status: :not_found
    end

    private

    # The document promises at most 100 a page; one request can't take the corpus.
    # Blank, zero or nonsense gets the default.
    def per_page
      asked = params[:per_page].to_i
      asked.positive? ? asked.clamp(1, MAX_PER_PAGE) : DEFAULT_PER_PAGE
    end
  end
end
