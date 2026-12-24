# frozen_string_literal: true

module Transcription
  # Undoes an accepted retime: the entry gets back the times it had and the
  # clip it had with them, together (PublishTiming), and the candidate is
  # marked reverted, with who did it and when. If the entry had no clip
  # then, or that clip is gone, one is cut for the old times.
  #
  # Only while the entry still has the retime's times and clip, and is
  # unconfirmed: a change made since is never overwritten unseen. The entry,
  # its text and its notes are never deleted. Undoing twice changes nothing
  # the second time.
  #
  #   service = Transcription::RevertRetime.new(candidate, by: admin)
  #   service.call  # => true, or false with service.error
  class RevertRetime
    attr_reader :error

    def self.call(...)
      new(...).call
    end

    def initialize(candidate, by:)
      @candidate = candidate
      @user = by
    end

    def call
      return fail_with("Only new times that were used can be undone.") unless @candidate.retime? && @candidate.accepted?

      publish = PublishTiming.new(@candidate.dictionary_entry, by: @user, via: PublishTiming::VIA_UNDO,
        region: @candidate.previous_region_start..@candidate.previous_region_end,
        expected_region: @candidate.region_start..@candidate.region_end,
        expected_clip_id: @candidate.media_blob_id,
        clip: @candidate.previous_media_blob)
      publish.call { revert! } || fail_with(publish.error)
    end

    private

    def revert!
      @candidate.lock!
      raise PublishTiming::Refused, "These times have already been undone." unless @candidate.accepted?

      @candidate.update!(status: :reverted, reverted_by: @user, reverted_at: Time.current)
    end

    def fail_with(message)
      @error = message
      false
    end
  end
end
