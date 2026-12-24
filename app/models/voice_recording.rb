# frozen_string_literal: true

require "open3"

class VoiceRecording < ApplicationRecord
  has_one_attached :media
  has_one_attached :audio_track
  has_many :dictionary_entries
  has_many :users, -> { distinct }, through: :dictionary_entries, source: :speaker, class_name: "User"
  # The same speakers as `users`, for lists that preload them: the preload
  # reads one row per recording and speaker rather than every line (#207).
  # speaker_lines are partial rows (no id) for that preload only; use
  # dictionary_entries for lines.
  has_many :speaker_lines, -> { select(:voice_recording_id, :speaker_id).distinct }, class_name: "DictionaryEntry"
  has_many :speakers, -> { distinct }, through: :speaker_lines, source: :speaker

  belongs_to :owner, class_name: "User", foreign_key: "user_id"
  belongs_to :location, optional: true
  belongs_to :claimed_by, class_name: "User", optional: true

  has_many :voice_recording_locations, dependent: :destroy
  has_many :transcription_runs, dependent: :destroy
  has_many :locations, through: :voice_recording_locations
  has_one :waveform, dependent: :delete

  # Peaks moved to their own table (#124). The old column stays in the database
  # until the owner drops it, but no query selects it any more.
  self.ignored_columns += ["peaks"]

  acts_as_taggable_on :tags

  # Recordings with something to play and a transcript to follow, for apps that
  # play them (the Android listening app). Audio is the extracted track of a
  # video, or the media itself when that is audio.
  scope :listenable, -> {
    audio_tracks = ActiveStorage::Attachment.where(record_type: "VoiceRecording", name: "audio_track").select(:record_id)
    audio_media = ActiveStorage::Attachment.where(record_type: "VoiceRecording", name: "media")
      .joins(:blob).merge(ActiveStorage::Blob.where("active_storage_blobs.content_type LIKE ?", "audio/%"))
      .select(:record_id)

    where("voice_recordings.dictionary_entries_count > 0")
      .where("voice_recordings.id IN (?) OR voice_recordings.id IN (?)", audio_tracks, audio_media)
  }

  # Filters for the recordings list (#207). Each is a subquery on ids rather
  # than a join, so a recording with a thousand lines still comes back once,
  # with no DISTINCT over whole rows.
  #
  #   VoiceRecording.spoken_by(User.where(dialect: :acaill))
  #   VoiceRecording.matching("pap", speakers: User.where(voice: :female))
  #   VoiceRecording.with_tag("ceol")

  # Recordings with a line spoken by one of these speakers (a User relation).
  scope :spoken_by, ->(speakers) {
    where(id: DictionaryEntry.where(speaker_id: speakers.select(:id)).select(:voice_recording_id))
  }

  # The title contains the text, or one of `lines` (a subquery of matching
  # entries' voice_recording_id) is in the recording.
  scope :titled, ->(text, lines: nil) {
    titled = where("voice_recordings.title LIKE ?", "%#{text}%")
    lines ? titled.or(where(id: lines)) : titled
  }

  # Titled, or a speaker's name contains the text. As the list always has, it
  # only counts recordings with a line from one of `speakers`, and a name
  # match must be one of those speakers.
  scope :matching, ->(text, speakers: User.all, lines: nil) {
    titled(text, lines: lines).spoken_by(speakers).or(spoken_by(speakers.named_like(text)))
  }

  scope :with_tag, ->(name) { where(id: VoiceRecording.tagged_with(name).select(:id)) }

  scope :unclaimed, -> { where(claimed_by_id: nil) }
  scope :claimed, -> { where.not(claimed_by_id: nil) }

  # Takes the recording to check through, or returns false if somebody else
  # already holds it. The condition lives in the UPDATE rather than in a read
  # followed by a write, so two people pressing at the same moment cannot both
  # come away believing it is theirs. Re-claiming your own is a no-op.
  def claim(user)
    rows = self.class
      .where(id: id, claimed_by_id: [nil, user.id])
      .update_all(claimed_by_id: user.id, claimed_at: Time.current)
    return false if rows.zero?

    reload
    true
  end

  def release!
    update!(claimed_by: nil, claimed_at: nil)
  end

  def claimed?
    claimed_by_id.present?
  end

  # Provide direct access to diarization_data JSON fields
  store_accessor :diarization_data, :segments, :source, :fotheidil_video_id, :diarization
  # Why the transcription pipeline last failed, and when (ISO 8601). Cleared
  # when it next completes (#293).
  store_accessor :diarization_data, :last_error, :failed_at
  # When the audio went to abair.ie, and when the lines of its transcript were
  # queued (ISO 8601). The pipeline's checks time out from these (#294).
  store_accessor :diarization_data, :submitted_at, :lines_queued_at

  # How long the pipeline waits for abair.ie's transcript after submission,
  # and for the lines while none has been made (#294).
  TRANSCRIPTION_TIMEOUT = 1.hour
  LINES_TIMEOUT = 30.minutes

  LAST_ERROR_LENGTH = 500

  # Until when the pipeline waits for this recording's transcript; nil before
  # it is submitted.
  def transcript_deadline
    Time.iso8601(submitted_at) + TRANSCRIPTION_TIMEOUT if submitted_at.present?
  end

  # Until when the pipeline waits for the lines: LINES_TIMEOUT after they were
  # queued or after the latest one was made, so a long recording whose lines
  # keep arriving isn't timed out. Nil before they are queued.
  def lines_deadline
    return if lines_queued_at.blank?

    [Time.iso8601(lines_queued_at), dictionary_entries.maximum(:created_at)].compact.max + LINES_TIMEOUT
  end

  # Processing, and its checks (ProcessFotheidilVideoJob) are still within
  # their deadline: not stuck.
  def transcription_checks_running?
    return false unless diarization_status == "processing"

    deadline = lines_deadline || transcript_deadline
    deadline.present? && deadline.future?
  end

  # Marks the transcription pipeline failed and keeps the reason on the record.
  def transcription_failed!(error)
    update!(diarization_status: "failed", last_error: error.to_s.truncate(LAST_ERROR_LENGTH), failed_at: Time.current.iso8601)
  end

  # Analyze transcript for location/speaker metadata
  def analyze_transcript
    AnalyzeVoiceRecordingJob.perform_later(self)
  end

  # The audio a listener hears: the extracted track of a video, or the
  # recording itself when it is audio. Nil when there is nothing to play.
  def listening_audio
    return audio_track if audio_track.attached?

    media if media.attached? && media.audio?
  end

  # A video with at least one timed line can carry Irish and English captions.
  def captionable?
    media.attached? && media.video? && dictionary_entries.active.timed.exists?
  end

  # The lines of the transcript, in the order they are heard. Only the ones a
  # person has checked, unless the caller says it can show the rest (each line
  # then says whether it was checked, so the app can mark the machine's work).
  def transcript_lines(include_unchecked: false)
    # Segments with no words yet (diarized, not transcribed) aren't lines.
    lines = dictionary_entries.active.where.not(region_start: nil).where.not(word_or_phrase: [nil, ""])
      .includes(:speaker).reorder(:region_start)
    include_unchecked ? lines : lines.confirmed_accuracy
  end

  def analyzed?
    metadata_analysis.present?
  end

  def dialect_region
    metadata_analysis&.dig("dialect_region")
  end

  def analysis_topics
    metadata_analysis&.dig("topics") || []
  end

  def analysis_speakers
    metadata_analysis&.dig("speakers") || []
  end

  def dialect_evidence
    metadata_analysis&.dig("dialect_evidence") || []
  end

  alias_attribute :name, :title

  def next
    VoiceRecording.where("id > ?", id).first
  end

  def prev
    VoiceRecording.where("id < ?", id).last
  end

  def meeting_id
    SecureRandom.uuid
  end

  def segments_count
    return 0 unless diarization_data.present?

    # Prefer Fotheidil segments over pyannote diarization
    (diarization_data["segments"] || diarization_data["diarization"])&.size || 0
  end

  def calculate_duration(path)
    result, = Open3.capture2("ffprobe", "-i", path.to_s, "-v", "quiet", "-print_format", "json", "-show_format", "-show_streams", "-hide_banner")
    JSON.parse(result).dig("format", "duration").to_f
  rescue => e
    # Return nil (not the truthy result of Logger#warn) so callers can rely on
    # `duration&.positive?` instead of crashing on `true.positive?`.
    Rails.logger.warn(["Duration calculation failed", e])
    nil
  end

  # Stores the waveform peaks the player draws from, so listeners don't have
  # to download and decode the whole recording just to see it.
  def generate_peaks
    source = listening_audio || media
    return unless source&.attached?

    peaks = source.open { |file| AudioPeaks.call(file.path) }
    Waveform.store(self, peaks)
  end

  def percentage_transcribed
    return 0 if duration_seconds.zero?
    return 0 if dictionary_entries_count.zero?

    # add pading between entries 0.5 seconds + sum of regions as percentage of duration.
    percentage = (((dictionary_entries_count - 1) * 0.5) + dictionary_entries.sum("region_end - region_start")).fdiv(duration_seconds).*(100).round
    percentage.clamp(0, 100)
  end

  def extract_audio_track
    return unless media.attached?
    return media unless media.content_type.start_with?("video/")
    return audio_track if audio_track.attached?

    Tempfile.create(["audio", ".mp3"], binmode: true) do |temp_audio|
      media.open do |file|
        system(
          "ffmpeg", "-i", file.path,
          "-vn",                   # Disable video processing
          "-acodec", "libmp3lame", # MP3
          "-b:a", "128k",          # CBR 128kbps — avoids browser VBR timing drift
          "-y",                    # Overwrite output file
          temp_audio.path
        )

        audio_track.attach(
          io: File.open(temp_audio.path),
          filename: "#{media.filename.base}.mp3",
          content_type: "audio/mpeg"
        )
      end
    end

    audio_track
  rescue => e
    Rails.logger.error("Audio conversion error: #{e.message}")
    raise
  end

  def completed?
    return false if dictionary_entries_count.zero?

    fully_transcribed? && fully_translated?
  end

  def fully_transcribed?
    return false if segments.blank? && diarization.blank?

    dictionary_entries_count >= expected_entries_count
  end

  # Segments count minus those legitimately skipped because a human entry
  # already covers that time range (Fotheidil overlap guard).
  def expected_entries_count
    source = segments || diarization
    return 0 if source.blank?

    source.count - segments_covered_by_human_entries
  end

  def fully_translated?
    dictionary_entries.where.not(translation: [nil, ""]).count.fdiv(dictionary_entries.count).*(100).round >= 75
  end

  private

  def segments_covered_by_human_entries
    return 0 unless segments.present?

    human_entries = dictionary_entries
      .where.not(speaker: User.where(role: :temporary))
      .where.not(region_start: nil)
      .where.not(region_end: nil)
      .to_a
    return 0 if human_entries.empty?

    segments.count do |seg|
      seg_start = seg["startTimeSeconds"]
      seg_end = seg["endTimeSeconds"]
      next false unless seg_start && seg_end

      human_entries.any? { |e| e.region_start < seg_end && e.region_end > seg_start }
    end
  end
end
