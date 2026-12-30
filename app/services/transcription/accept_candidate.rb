# frozen_string_literal: true

module Transcription
  # Accepts one candidate from a transcription run (#133), on a person's say-so.
  #
  # - A `differs` candidate puts its new Irish on the entry through the entry's
  #   own update, so paper_trail keeps the old text and every validation applies.
  #   The translation is kept as it was, and remembered on the candidate so the
  #   entry can say it may now be out of date. A confirmed entry is never
  #   changed: it has to be deconfirmed first.
  # - A `timing` candidate gives an entry that has no times the times found for
  #   it, and nothing else. An entry that has times is left alone, confirmed or
  #   not, since nothing is being replaced. Its audio clip follows in a job.
  # - A `new_segment` candidate becomes a new unconfirmed entry, set up the way
  #   the import pipeline sets one up: its audio clip, translation and tags
  #   follow in PostProcessEntryJob. Its speaker is left for a person to choose,
  #   because a new Fotheidil job numbers its speakers afresh.
  # - A `retime` candidate replaces an entry's times and clip together, through
  #   AcceptRetime: its clip is cut before anything is locked or changed.
  # - A `supersede` candidate supersedes its entry by the line kept in its
  #   place, through AcceptSupersession, which checks both lines first.
  #
  # `current_text` is the entry's text as the person saw it. If the entry has
  # changed since, nothing is changed, so a correction made meanwhile is never
  # overwritten unseen. `via` is recorded on the candidate as how it was
  # decided: TranscriptionCandidate::VIA_ASSISTANT through accept_suggestion.
  #
  #   service = Transcription::AcceptCandidate.new(candidate, by: user)
  #   service.call  # => true, or false with service.error
  class AcceptCandidate
    attr_reader :error

    def self.call(...)
      new(...).call
    end

    def initialize(candidate, by:, current_text: nil, via: nil)
      @candidate = candidate
      @user = by
      @current_text = current_text
      @resolved_via = via
    end

    def call
      return accept_retime if @candidate.retime?
      return accept_supersession if @candidate.supersede?

      @candidate.with_lock do
        next fail_with("This line has already been #{@candidate.status}.") unless @candidate.pending?

        apply
      end
      @added_entry&.post_process
      EntryAudioSnippetJob.perform_later(@timed_entry) if @timed_entry
      @error.nil?
    rescue ActiveRecord::RecordInvalid => e
      fail_with(e.record.errors.full_messages.to_sentence)
    end

    private

    def accept_retime
      service = AcceptRetime.new(@candidate, by: @user, via: @resolved_via)
      service.call || fail_with(service.error)
    end

    def accept_supersession
      service = AcceptSupersession.new(@candidate, by: @user, via: @resolved_via)
      service.call || fail_with(service.error)
    end

    def apply
      case @candidate.kind
      when "new_segment" then add_entry
      when "timing" then set_timing
      else replace_text
      end
    end

    def set_timing
      entry = @candidate.dictionary_entry
      entry.lock!
      return fail_with("This line has times already. Nothing was changed.") if entry.region_start.present? || entry.region_end.present?

      entry.update!(region_start: @candidate.region_start, region_end: @candidate.region_end)
      resolve!
      @timed_entry = entry
    end

    def replace_text
      entry = @candidate.dictionary_entry
      entry.lock!
      return fail_with("This line is confirmed. Deconfirm it first to use the new text.") if entry.confirmed?
      return fail_with("This line has changed since the page was loaded. Look at it again before choosing.") if changed_since_seen?(entry)

      PaperTrail.request(controller_info: {via: via}) { entry.update!(word_or_phrase: @candidate.word_or_phrase) }
      resolve!(translation_at_acceptance: entry.translation)
    end

    # The segment id is left off: the new job numbers its segments afresh, so
    # it could match an imported entry's id (the pipeline's idempotency key).
    def add_entry
      recording = @candidate.transcription_run.voice_recording
      entry = DictionaryEntry.new(
        voice_recording: recording,
        owner: recording.owner,
        region_start: @candidate.region_start,
        region_end: @candidate.region_end,
        word_or_phrase: @candidate.word_or_phrase,
        added_in_review: true
      )
      entry.save!
      AsrHypothesis.record(entry, provider: "fotheidil", text: @candidate.word_or_phrase)
      resolve!(dictionary_entry: entry)
      @added_entry = entry
    end

    def resolve!(**attrs)
      @candidate.update!(status: :accepted, resolved_by: @user, resolved_at: Time.current, resolved_via: @resolved_via, **attrs)
    end

    # Marks the version when the text was the assistant's suggestion, so the
    # history shows where it came from as well as who chose it.
    def via
      SuggestCorrection::VIA_ACCEPTED if @candidate.transcription_run.assistant?
    end

    def changed_since_seen?(entry)
      !@current_text.nil? && entry.word_or_phrase.to_s != @current_text.to_s
    end

    def fail_with(message)
      @error = message
      false
    end
  end
end
