# frozen_string_literal: true

module Transcription
  # Puts the assistant's new times for a line in front of a person: a pending
  # `retime` candidate in the recording's open assistant run, reviewed on the
  # same page as its text suggestions. Nothing on the entry changes until a
  # person uses it (AcceptRetime), and it is never used in bulk.
  #
  # `expected_start`/`expected_end` are the times the assistant read. The entry
  # must still have them now, and when the proposal is used. A confirmed line
  # isn't retimed: it is deconfirmed first (set_entry_accuracy), and can be
  # confirmed again once its new times are in. A second proposal for a line
  # still waiting replaces the first.
  #
  #   service = Transcription::ProposeRetime.new(entry, by: admin, expected_start: 9.1, expected_end: 13.8,
  #     region_start: 12.5, region_end: 17.25, evidence: "The words start at 12.5s; 9.1s is the end of the previous line")
  #   service.call       # => true, or false with service.error
  #   service.candidate  # => the pending TranscriptionCandidate
  class ProposeRetime
    attr_reader :entry, :candidate, :error

    def initialize(entry, by:, expected_start:, expected_end:, region_start:, region_end:, evidence:)
      @entry = entry
      @user = by
      @expected = [expected_start, expected_end]
      @proposed = [region_start, region_end]
      @evidence = evidence.to_s.strip
    end

    def call
      reason = refusal
      return fail_with(reason) if reason

      run = TranscriptionRun.open_assistant_run_for(entry.voice_recording, by: @user)
      Pundit.authorize(@user, run, :update?)
      TranscriptionRun.transaction do
        run.save! if run.new_record?
        @candidate = run.transcription_candidates.find_or_initialize_by(dictionary_entry: entry, kind: :retime)
        next fail_with("New times for this line were already #{@candidate.status} in the review that is still open. They can be proposed again once that review is finished.") unless @candidate.pending?

        @candidate.update!(region_start: @proposed.first, region_end: @proposed.last, region_id: entry.region_id,
          previous_region_start: entry.region_start, previous_region_end: entry.region_end,
          word_or_phrase: entry.word_or_phrase.to_s, evidence: @evidence)
      end
      @error.nil?
    rescue ActiveRecord::RecordInvalid => e
      fail_with(e.record.errors.full_messages.to_sentence)
    end

    private

    def refusal
      return "Give the times as numbers of seconds." unless (@expected + @proposed).all? { |time| time.is_a?(Numeric) && time.to_f.finite? }
      return "Say why the times are wrong (evidence): what you heard or read that puts the line there." if @evidence.blank?
      return "Skipped: it has no recording. Entries without one are legacy and are not retimed." if entry.voice_recording_id.nil?
      return "It has no times yet, so there is nothing to retime." if entry.region_start.nil? || entry.region_end.nil?
      return "It is superseded by line #{entry.superseded_by_id}, so it isn't shown and isn't retimed." if entry.superseded?
      return "It is confirmed. Deconfirm it first (set_entry_accuracy, status \"unconfirmed\"), then propose the new times; it can be confirmed again once they are used." if entry.confirmed?
      return "Its times have changed since you read them: they are now #{entry.region_start.to_f}–#{entry.region_end.to_f}. Read it again before proposing." unless same?(@expected, current)

      "The proposed times are the line's current times." if same?(@proposed, current)
    end

    def current
      [entry.region_start, entry.region_end]
    end

    def same?(one, other)
      PublishTiming.same_region?(one.first..one.last, other.first..other.last)
    end

    def fail_with(message)
      @error = message
      false
    end
  end
end
