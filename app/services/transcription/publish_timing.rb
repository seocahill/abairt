# frozen_string_literal: true

require "open3"

module Transcription
  # Puts new times on an entry together with the clip cut for them, so a page,
  # the API and the MCP never show the clip for one stretch of the recording
  # beside the times of another. Used to accept a retime and to undo one.
  #
  # 1. The clip is cut first (or `clip` is given, e.g. the one an undo puts
  #    back), outside any transaction: ffmpeg and the recording's download can
  #    take a while, and a failed cut must leave the entry as it was.
  # 2. Then, with the entry locked, it checks the entry still has
  #    `expected_region` and the clip `expected_clip_id`, and is unconfirmed.
  # 3. The entry's clip is detached but kept (`previous_clip` names it), the
  #    new clip attached and the times saved as one versioned update, marked
  #    with `via`. The block, if given, runs in the same transaction (to
  #    resolve the candidate); raise Refused there to change nothing.
  #
  # A clip it cut is deleted again if nothing was published.
  #
  #   publish = Transcription::PublishTiming.new(entry, by: admin, region: 12.5..17.25,
  #     expected_region: 9.1..13.8, expected_clip_id: entry.media.blob&.id, via: "retime")
  #   publish.call  # => true, or false with publish.error
  #   publish.previous_clip  # => the clip the entry had, still stored
  class PublishTiming
    class Refused < StandardError; end

    VIA_RETIME = "retime"
    VIA_UNDO = "retime_undo"
    # Times are compared to the millisecond: the MCP sends floats, the column
    # is a decimal.
    PRECISION = 3
    # A clip whose length is further than this from the times it was cut for
    # is not used: ffmpeg cut the wrong thing.
    LENGTH_TOLERANCE = 1.0

    attr_reader :entry, :error, :clip, :previous_clip

    def initialize(entry, by:, region:, expected_region:, expected_clip_id:, via:, clip: nil)
      @entry = entry
      @user = by
      @region = region
      @expected_region = expected_region
      @expected_clip_id = expected_clip_id
      @via = via
      @clip = clip
      @staged = clip.nil?
    end

    def self.same_region?(one, other)
      [one.begin, one.end].map { |time| time.to_d.round(PRECISION) } == [other.begin, other.end].map { |time| time.to_d.round(PRECISION) }
    end

    def call
      return fail_with(confirmed_message) if entry.confirmed?

      @clip ||= stage
      ActiveRecord::Base.transaction do
        entry.lock!
        refuse_unless_current
        publish
        yield @previous_clip if block_given?
      end
      @published = true
    rescue Refused, ActiveRecord::RecordInvalid => e
      fail_with(e.is_a?(Refused) ? e.message : e.record.errors.full_messages.to_sentence)
    ensure
      @clip.purge if @staged && @clip && !@published
    end

    private

    def stage
      path = AudioSnippetService.new(entry, region: @region).cut
      raise Refused, "The new clip couldn't be cut: the line has no recording." unless path

      check_length(path)
      ActiveStorage::Blob.create_and_upload!(io: File.open(path), filename: "#{entry.id}.mp3", content_type: "audio/mpeg")
    rescue RuntimeError => e
      raise Refused, "The new clip couldn't be cut, so nothing was changed: #{e.message.truncate(200)}"
    ensure
      File.delete(path) if path && File.exist?(path)
    end

    def check_length(path)
      stdout, _stderr, status = Open3.capture3("ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", path)
      length = stdout.to_f
      wanted = (@region.end - @region.begin).to_f
      return if status.success? && length.positive? && (length - wanted).abs <= LENGTH_TOLERANCE

      raise Refused, "The new clip came out #{length.round(2)}s long instead of #{wanted.round(2)}s, so nothing was changed."
    end

    def refuse_unless_current
      raise Refused, confirmed_message if entry.confirmed?
      raise Refused, "This line's times have changed since: they are now #{entry.region_start.to_f}–#{entry.region_end.to_f}. Nothing was changed." unless current_region?
      raise Refused, "This line's clip has changed since. Nothing was changed." unless entry.media.attachment&.blob_id == @expected_clip_id
    end

    def current_region?
      entry.region_start && entry.region_end && self.class.same_region?(entry.region_start..entry.region_end, @expected_region)
    end

    def publish
      @previous_clip = entry.media.blob if entry.media.attached?
      entry.media.detach if entry.media.attached?
      PaperTrail.request(whodunnit: @user.id.to_s, controller_info: {via: @via}) do
        entry.update!(region_start: @region.begin, region_end: @region.end)
      end
      entry.media.attach(@clip)
    end

    def confirmed_message
      "This line is confirmed. Deconfirm it first to change its times."
    end

    def fail_with(message)
      @error = message
      false
    end
  end
end
