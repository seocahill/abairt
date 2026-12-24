# frozen_string_literal: true

module Transcription
  # Puts the assistant's correction of a line in front of a person instead of
  # making it: a pending `differs` candidate in the recording's open assistant
  # run, reviewed on the same page as a re-transcription. Nothing on the entry
  # changes until a person uses it, through AcceptCandidate.
  #
  # The open assistant run is the one with suggestions still waiting; when
  # there is none a new one is started. A second suggestion for a line still
  # waiting replaces the first.
  #
  #   service = Transcription::SuggestCorrection.new(entry, by: user, text: "corrected")
  #   service.call       # => true, or false with service.error
  #   service.candidate  # => the pending TranscriptionCandidate
  class SuggestCorrection
    # On the version made when a person uses one of these suggestions.
    VIA_ACCEPTED = "mcp_suggestion"

    attr_reader :candidate, :error

    def initialize(entry, by:, text:)
      @entry = entry
      @user = by
      @text = text
    end

    def call
      return fail_with("It has no times in its recording, so it can't be put up for review.") if @entry.region_start.nil? || @entry.region_end.nil?

      run = TranscriptionRun.open_assistant_run_for(@entry.voice_recording, by: @user)
      Pundit.authorize(@user, run, :update?)
      run.save! if run.new_record?
      @candidate = run.transcription_candidates.find_or_initialize_by(dictionary_entry: @entry, kind: :differs)
      return fail_with("A suggestion for this line was already #{@candidate.status} in the review that is still open. It can be suggested again once that review is finished.") unless @candidate.pending?

      @candidate.update!(word_or_phrase: @text, region_start: @entry.region_start, region_end: @entry.region_end, region_id: @entry.region_id)
      true
    end

    private

    def fail_with(message)
      @error = message
      false
    end
  end
end
