# frozen_string_literal: true

require "open3"

module Asr
  # Runs abair.ie's current recogniser over a short stretch of a recording, to
  # compare fresh output with the transcript held for it. Read-only: nothing
  # is saved and no entry changes.
  #
  # The clip is cut by ffmpeg straight from storage (it seeks, so a long
  # recording isn't downloaded whole) to 16kHz mono WAV.
  #
  #   Asr::ClipRecognition.new(VoiceRecording.find(2), start_seconds: 60, end_seconds: 68).call
  #   # => {recording_id: 2, start_seconds: 60.0, end_seconds: 68.0, text: "go dtí tús ...", ...}
  class ClipRecognition
    class Error < StandardError; end

    MAX_SECONDS = Fotheidil::ApiService::RECOGNITION_MAX_SECONDS
    ENDPOINT = "#{Fotheidil::ApiService::BASE_URL}/recognition/batch"

    def initialize(recording, start_seconds:, end_seconds:, client: Fotheidil::ApiService.new)
      @recording = recording
      @start = start_seconds.to_f
      @end = end_seconds.to_f
      @client = client
    end

    def call
      check!
      result = Tempfile.create(["clip", ".wav"], binmode: true) do |clip|
        cut(clip.path)
        @client.recognise(clip.path)
      end

      {
        recording_id: @recording.id,
        start_seconds: @start,
        end_seconds: @end,
        text: result["text"],
        captpunct_applied: result["captpunct_applied"],
        provider: "abair",
        endpoint: ENDPOINT,
        model: nil,
        request_id: result["request_id"],
        timestamps: "Only the clip's own start and end, in the recording's time: the recogniser returns no word or segment timings."
      }
    rescue Fotheidil::ApiService::Error => e
      raise Error, e.message
    end

    private

    def check!
      raise Error, "start_seconds must be 0 or more." if @start.negative?
      raise Error, "end_seconds must be after start_seconds." unless @end > @start
      raise Error, "Clips are limited to #{MAX_SECONDS} seconds; this one is #{(@end - @start).round(1)}." if @end - @start > MAX_SECONDS
      raise Error, "The recording is only #{duration.round(1)} seconds long." if duration.positive? && @start >= duration
      raise Error, "This recording has no audio." unless attachment&.attached?

      @end = [@end, duration].min if duration.positive? # a clip running past the end stops there
    end

    def cut(path)
      command = ["ffmpeg", "-v", "error", "-nostdin", "-ss", @start.to_s, "-t", (@end - @start).to_s,
        "-i", source, "-vn", "-ac", "1", "-ar", "16000", "-acodec", "pcm_s16le", "-y", path]
      _stdout, stderr, status = Open3.capture3(*command)
      raise Error, "Couldn't cut the clip: #{stderr.lines.last(3).join.strip}" unless status.success?
    end

    # The smaller 16kHz mono track when there is one, otherwise the original.
    def attachment
      @attachment ||= [@recording.audio_track, @recording.media].find(&:attached?)
    end

    # A local path on disk storage; otherwise the stored file's URL, which
    # ffmpeg reads with range requests.
    def source
      blob = attachment.blob
      blob.service.respond_to?(:path_for) ? blob.service.path_for(blob.key) : blob.url(expires_in: 5.minutes)
    end

    def duration
      @recording.duration_seconds.to_f
    end
  end
end
