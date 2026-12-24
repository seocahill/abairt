require "open3"

# Cuts an entry's audio clip from its recording with ffmpeg.
#
# `region` is the stretch of the recording to cut, the entry's own times by
# default. Each cut goes to a file of its own, so two cuts of one entry never
# write over each other.
#
# - `process` cuts and attaches the clip, unless the entry's times have
#   changed while it was cutting: a slow or late job never puts the clip for
#   old times on an entry that has new ones. Returns the clip's path (the
#   caller deletes it), or nil when nothing was attached.
# - `cut` only cuts, for a caller that publishes the clip itself
#   (Transcription::PublishTiming). Raises if ffmpeg fails or cuts nothing.
#
#   path = AudioSnippetService.new(entry, region: 12.5..17.25).cut
class AudioSnippetService
  def initialize(dictionary_entry, source_file_path = nil, region: nil)
    @entry = dictionary_entry
    @source_file_path = source_file_path
    @voice_recording = dictionary_entry.voice_recording
    @region = region || (dictionary_entry.region_start..dictionary_entry.region_end)
    @output_path = File.join(Dir.tmpdir, "entry-#{dictionary_entry.id}-#{SecureRandom.hex(6)}.mp3")
  end

  def process
    return unless cut
    return @output_path if attach_unless_moved

    File.delete(@output_path)
    nil
  end

  def cut
    return unless @voice_recording

    if @source_file_path && File.exist?(@source_file_path)
      process_audio_segment(@source_file_path)
    else
      @voice_recording.media.open { |file| process_audio_segment(file.path) }
    end
    raise "Failed to process audio segment: ffmpeg wrote nothing" unless File.size?(@output_path)

    @output_path
  end

  private

  def attach_unless_moved
    return attach unless @entry.persisted?

    @entry.with_lock do
      next attach if current_region?

      Rails.logger.warn("DictionaryEntry##{@entry.id} has new times; its clip for #{@region} was not attached")
      false
    end
  end

  def attach
    @entry.media.attach(io: File.open(@output_path), filename: "#{@entry.id}.mp3")
    true
  end

  def current_region?
    @entry.region_start.to_d == @region.begin.to_d && @entry.region_end.to_d == @region.end.to_d
  end

  def process_audio_segment(input_path)
    codec_args = @voice_recording.media.audio? ? ["-c:a", "copy"] : ["-vn"]
    duration = @region.end.to_d - @region.begin.to_d
    command = ["ffmpeg", "-y", "-ss", @region.begin.to_s, "-i", input_path.to_s, "-t", duration.to_s, *codec_args, @output_path]

    _stdout, stderr, status = Open3.capture3(*command)

    unless status.success?
      Rails.logger.error("FFmpeg error: #{stderr}")
      raise "Failed to process audio segment: #{stderr}"
    end
  end
end
