# frozen_string_literal: true

module Transcription
  # The assistant's correction of an entry's Irish, on behalf of `by`. It is
  # always kept, in one of two ways:
  #
  # - `:applied`: the line is still untouched machine ASR (see AsrProvenance)
  #   and reads as the caller saw it (`expected_text`), so the correction is
  #   saved on the entry through its own versioned update. PaperTrail keeps the
  #   old Irish; the version is attributed to `by` and marked `via: "mcp"`.
  # - `:suggested`: anything else (a person may have worked on it, it is or was
  #   confirmed, its origin is unknown, or it changed since it was read). The
  #   entry is left alone and the correction waits for a person to review
  #   (SuggestCorrection). `reason` says why it wasn't applied.
  #
  # Entries with no recording are legacy ones and are skipped either way.
  #
  # The entry is re-read under a lock and every check is made inside that one
  # transaction, so a person's change made meanwhile is never overwritten.
  # Only the Irish ever changes: the English translation, the confirmation
  # status and the raw ASR kept for the entry are left as they were, so the
  # translation may no longer fit the new Irish.
  #
  #   service = Transcription::CorrectAsr.new(entry, by: user, expected_text: "as seen", replacement: "corrected")
  #   service.call     # => true, or false with service.error
  #   service.outcome  # => :applied or :suggested
  class CorrectAsr
    VIA = "mcp"

    attr_reader :entry, :error, :outcome, :reason, :previous_text, :version, :candidate

    def self.call(...)
      new(...).call
    end

    def initialize(entry, by:, expected_text:, replacement:)
      @entry = entry
      @user = by
      @expected_text = expected_text.to_s
      @replacement = replacement.to_s.strip
    end

    def call
      return fail_with("Give the corrected Irish: it cannot be blank.") if @replacement.blank?
      return fail_with("Skipped: it has no recording. Entries without one are legacy and are not corrected here.") if entry.voice_recording_id.nil?

      entry.with_lock { apply_or_suggest }
      @error.nil?
    rescue ActiveRecord::RecordInvalid => e
      fail_with(e.record.errors.full_messages.to_sentence)
    end

    private

    def apply_or_suggest
      return fail_with("The correction is the same as the current Irish. Nothing was changed.") if @replacement == entry.word_or_phrase

      @reason = reason_not_to_apply
      @reason ? suggest : apply
    end

    def reason_not_to_apply
      return "It has changed since it was read." unless entry.word_or_phrase.to_s == @expected_text

      AsrProvenance.new(entry).refusal
    end

    def apply
      Pundit.authorize(@user, entry, :update?)
      @previous_text = entry.word_or_phrase
      PaperTrail.request(whodunnit: @user.id.to_s, controller_info: {via: VIA}) do
        entry.update!(word_or_phrase: @replacement)
      end
      @version = entry.versions.reorder(:id).last
      @outcome = :applied
    end

    def suggest
      suggestion = SuggestCorrection.new(entry, by: @user, text: @replacement)
      return fail_with("Not applied (#{@reason}) and not put up for review: #{suggestion.error}") unless suggestion.call

      @candidate = suggestion.candidate
      @outcome = :suggested
    end

    def fail_with(message)
      @error = message
      false
    end
  end
end
