# frozen_string_literal: true

module Transcription
  # A person uses the new times of a `retime` candidate (see ProposeRetime).
  #
  # The times are checked again (within the recording, start before end), and
  # the entry must still have the times the proposal was made against, the
  # clip it has as this starts, and be unconfirmed. Then PublishTiming puts
  # the new times and their clip on the entry together, and the candidate is
  # marked accepted in the same transaction, recording the clip the entry had
  # so the change can be undone (RevertRetime). The Irish, the translation,
  # the speaker, the credits, the notes and every association stay as they
  # were. Using the same candidate twice changes nothing the second time.
  #
  #   service = Transcription::AcceptRetime.new(candidate, by: admin)
  #   service.call  # => true, or false with service.error
  class AcceptRetime
    attr_reader :error

    def self.call(...)
      new(...).call
    end

    def initialize(candidate, by:, via: nil)
      @candidate = candidate
      @user = by
      @resolved_via = via
    end

    def call
      return fail_with("These times have already been #{@candidate.status}.") unless @candidate.pending?
      return fail_with(@candidate.errors.full_messages.to_sentence) unless @candidate.valid?

      entry = @candidate.dictionary_entry
      publish = PublishTiming.new(entry, by: @user, via: PublishTiming::VIA_RETIME,
        region: @candidate.region_start..@candidate.region_end,
        expected_region: @candidate.previous_region_start..@candidate.previous_region_end,
        expected_clip_id: entry.media.attachment&.blob_id)
      publish.call { |previous_clip| resolve!(previous_clip, publish.clip) } || fail_with(publish.error)
    end

    private

    def resolve!(previous_clip, clip)
      @candidate.lock!
      raise PublishTiming::Refused, "These times have already been #{@candidate.status}." unless @candidate.pending?

      @candidate.update!(status: :accepted, resolved_by: @user, resolved_at: Time.current, resolved_via: @resolved_via,
        previous_media_blob: previous_clip, media_blob: clip)
    end

    def fail_with(message)
      @error = message
      false
    end
  end
end
