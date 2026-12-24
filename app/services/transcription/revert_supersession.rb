# frozen_string_literal: true

module Transcription
  # Undoes an accepted supersession: the line is active again, exactly as it
  # was before (shown, searched, counted and trained on as then), and the
  # candidate is marked reverted, with who did it and when. Versioned via
  # "supersede_undo".
  #
  # Only while the line is still superseded by the same line, and reads as it
  # did when it was proposed (text, translation, times, speaker, credit,
  # confirmation, clip): a change made since is looked at first, never
  # brought back unseen. Undoing twice changes nothing the second time.
  #
  #   service = Transcription::RevertSupersession.new(candidate, by: admin)
  #   service.call  # => true, or false with service.error
  class RevertSupersession
    VIA = "supersede_undo"
    # What a supersession itself changes, so not a change made since.
    OWN_FIELDS = %w[superseded_by_id updated_at].freeze

    attr_reader :error

    def self.call(...)
      new(...).call
    end

    def initialize(candidate, by:)
      @candidate = candidate
      @user = by
    end

    def call
      ActiveRecord::Base.transaction do
        @candidate.lock!
        entry = @candidate.dictionary_entry.lock!
        reason = refusal(entry)
        raise AcceptSupersession::Refused, reason if reason

        PaperTrail.request(whodunnit: @user.id.to_s, controller_info: {via: VIA}) do
          entry.update!(superseded_by: nil, superseded_at: nil)
        end
        @candidate.update!(status: :reverted, reverted_by: @user, reverted_at: Time.current)
      end
      true
    rescue AcceptSupersession::Refused => e
      fail_with(e.message)
    rescue ActiveRecord::RecordInvalid => e
      fail_with(e.record.errors.full_messages.to_sentence)
    end

    private

    def refusal(entry)
      return "Only a supersession that was accepted can be undone." unless @candidate.supersede? && @candidate.accepted?
      return "The line isn't superseded by line #{@candidate.retained_entry_id} any more, so there is nothing to undo." unless entry.superseded_by_id == @candidate.retained_entry_id

      "The line has changed since it was superseded. Look at it in its versions before bringing it back." unless unchanged?(entry)
    end

    def unchanged?(entry)
      LineSnapshot.of(entry).except(*OWN_FIELDS) == @candidate.entry_snapshot.except(*OWN_FIELDS)
    end

    def fail_with(message)
      @error = message
      false
    end
  end
end
