# frozen_string_literal: true

module Transcription
  # Puts a line that repeats another line of its recording in front of a
  # person: a pending `supersede` candidate in the recording's open assistant
  # run, saying `entry` should be superseded by `retained`. Nothing on either
  # line changes until a person accepts it (AcceptSupersession), and it is
  # never accepted in bulk.
  #
  # `expected` and `expected_retained` are the two lines as the proposer read
  # them (LineSnapshot::EXPECTED: text, translation, times, updated_at); both
  # must still read so. The whole of both lines (credit, confirmation, clip
  # too) is kept on the candidate, and must still be so when it is accepted.
  #
  # Refused: a line superseding itself, lines of different recordings, a line
  # already superseded or standing in for others, a kept line that is itself
  # superseded, a confirmed line (deconfirm it first: set_entry_accuracy), a
  # line without times, no evidence. Times that overlap are not evidence of a
  # repeat on their own: two people can speak at once.
  #
  #   service = Transcription::ProposeSupersession.new(entry, retained:, by: admin,
  #     expected: {...}, expected_retained: {...}, evidence: "Repeats 32010's words at 146s, where 32026 is spoken")
  #   service.call       # => true, or false with service.error
  #   service.candidate  # => the pending TranscriptionCandidate
  class ProposeSupersession
    attr_reader :entry, :retained, :candidate, :error

    def initialize(entry, retained:, by:, expected:, expected_retained:, evidence:)
      @entry = entry
      @retained = retained
      @user = by
      @expected = expected.to_h
      @expected_retained = expected_retained.to_h
      @evidence = evidence.to_s.strip
    end

    def call
      reason = refusal
      return fail_with(reason) if reason

      run = TranscriptionRun.open_assistant_run_for(entry.voice_recording, by: @user)
      Pundit.authorize(@user, run, :update?)
      TranscriptionRun.transaction do
        run.save! if run.new_record?
        @candidate = run.transcription_candidates.find_or_initialize_by(dictionary_entry: entry, kind: :supersede)
        next fail_with("Superseding this line was already #{@candidate.status} in the review that is still open. It can be proposed again once that review is finished.") unless @candidate.pending?

        @candidate.update!(retained_entry: retained, region_start: entry.region_start, region_end: entry.region_end,
          region_id: entry.region_id, word_or_phrase: entry.word_or_phrase.to_s, evidence: @evidence,
          entry_snapshot: LineSnapshot.of(entry), retained_entry_snapshot: LineSnapshot.of(retained))
      end
      @error.nil?
    rescue ActiveRecord::RecordInvalid => e
      fail_with(e.record.errors.full_messages.to_sentence)
    end

    private

    def refusal
      return "Say why this line repeats the other (evidence): what you heard or read. Times that overlap are not enough on their own." if @evidence.blank?
      return "Skipped: it has no times, so it isn't in the read-along or the captions." if entry.region_start.nil? || entry.region_end.nil?
      return "It is superseded already (by line #{entry.superseded_by_id})." if entry.superseded?

      entry.supersession_refusal(retained) || confirmed_refusal || stale_refusal(entry, @expected, "this line") ||
        stale_refusal(retained, @expected_retained, "line #{retained.id}")
    end

    def confirmed_refusal
      "It is confirmed. Deconfirm it first (set_entry_accuracy, status \"unconfirmed\") if it really repeats line #{retained.id}." if entry.confirmed?
    end

    def stale_refusal(line, expected, name)
      missing = LineSnapshot.missing(expected)
      return "Give #{missing.to_sentence} for #{name}, exactly as you read them." if missing.any?

      changed = LineSnapshot.mismatches(line, expected)
      "The #{changed.to_sentence} of #{name} changed since you read it. Read it again before proposing." if changed.any?
    end

    def fail_with(message)
      @error = message
      false
    end
  end
end
