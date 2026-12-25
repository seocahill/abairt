# frozen_string_literal: true

# Recordings still on their way through abair.ie, and where each one is, for
# the Processing filter on the admin's Recordings page and the inbox (#295):
# importing, waiting to start, transcribing, making lines, or failed and why.
# Read-only, and a fixed number of queries however many recordings: every
# stage comes from the recording's own row.
#
#   recordings = RecordingPipeline.recordings          # in flight or failed, newest first
#   RecordingPipeline.new(recordings).for(recording)
#   # => #<data Row stage: :making_lines, detail: "412 of 730", job_id: "4470", error: nil, failed_at: nil>
#   RecordingPipeline.failed.count                     # => 1
#   RecordingPipeline.abair_key                        # => {"tier" => "basic", "tokens_left" => 499987, ...} or nil
#   RecordingPipeline.next_automatic_try               # => when FotheidilFixerJob next runs, or nil
class RecordingPipeline
  Row = Data.define(:stage, :detail, :job_id, :error, :failed_at, :queued) do
    def failed? = stage == :failed

    # The rows "Try again now" belongs on: nothing else is moving them along.
    def retryable? = stage.in?(%i[failed waiting]) && !queued
  end

  UNFINISHED = %w[pending processing failed].freeze
  ABAIR_KEY_CACHE = "abair_key_status"
  ABAIR_KEY_TIMEOUT = 3 # seconds, so a slow abair.ie can't hold the page
  UNAVAILABLE = "unavailable"

  # In flight or failed: a transcription or import that is pending, running or
  # failed, or media with no lines yet that never finished. Skipped imports
  # are left out.
  def self.recordings(search: nil)
    scope = VoiceRecording.where(diarization_status: UNFINISHED)
      .or(VoiceRecording.where(import_status: UNFINISHED))
      .or(VoiceRecording.where(dictionary_entries_count: 0, id: media_ids).where(not_completed))
      .where("voice_recordings.import_status IS NULL OR voice_recordings.import_status != 'skipped'")
    scope = scope.where("voice_recordings.title LIKE ?", "%#{VoiceRecording.sanitize_sql_like(search)}%") if search.present?
    scope.order(created_at: :desc, id: :desc)
  end

  def self.failed
    recordings.where("voice_recordings.diarization_status = 'failed' OR voice_recordings.import_status = 'failed'")
  end

  def self.media_ids
    ActiveStorage::Attachment.where(record_type: "VoiceRecording", name: "media").select(:record_id)
  end

  def self.not_completed
    "voice_recordings.diarization_status IS NULL OR voice_recordings.diarization_status != 'completed'"
  end

  # abair.ie's answer about our key (tier, status, tokens left), kept for ten
  # minutes. Nil when abair.ie can't be reached, refuses or answers with
  # something else; that is kept for a minute, so an outage doesn't make every
  # load wait on abair.ie again.
  def self.abair_key
    status = Rails.cache.fetch(ABAIR_KEY_CACHE, expires_in: 10.minutes) do
      Fotheidil::ApiService.new.key_status(timeout: ABAIR_KEY_TIMEOUT).then { |answer| answer.is_a?(Hash) ? answer : UNAVAILABLE }
    rescue => e # any failure: this is a status card, not the pipeline
      Rails.logger.warn "abair.ie key status unavailable: #{e.class}: #{e.message}"
      UNAVAILABLE
    end
    return status if status.is_a?(Hash)

    Rails.cache.write(ABAIR_KEY_CACHE, UNAVAILABLE, expires_in: 1.minute) if status
    nil
  end

  # When FotheidilFixerJob, which retries one stuck recording a run, next
  # runs. Nil when it isn't scheduled here (it only runs in production).
  def self.next_automatic_try
    SolidQueue::RecurringTask.find_by(key: "fotheidil_fixer")&.next_time
  rescue ActiveRecord::ActiveRecordError
    nil
  end

  # Takes the page's recordings, as RecordingProgress does. Every stage comes
  # from the recording's own row; whether a job is already queued for them is
  # one query for the lot.
  def initialize(recordings = [], now: Time.current)
    @ids = recordings.map(&:id)
    @now = now
  end

  def for(recording)
    stage, detail = stage_of(recording)
    Row.new(stage:, detail:, job_id: recording.fotheidil_video_id.presence,
      error: recording.last_error.presence, failed_at: parse_time(recording.failed_at),
      queued: queued_ids.include?(recording.id))
  end

  # Ids of these recordings with a ProcessFotheidilVideoJob not yet finished
  # (queued, scheduled to check again, or running), so "Try again now" isn't
  # pressed twice into two chains of checks.
  def queued_ids
    @queued_ids ||= queued_jobs.pluck(Arel.sql("json_extract(arguments, '$.arguments[0]')")).to_set
  rescue ActiveRecord::ActiveRecordError
    @queued_ids = Set.new
  end

  private

  def queued_jobs
    return SolidQueue::Job.none if @ids.empty?

    SolidQueue::Job.where(class_name: "ProcessFotheidilVideoJob", finished_at: nil)
      .where("json_extract(arguments, '$.arguments[0]') IN (?)", @ids)
  end

  def stage_of(recording)
    if failed?(recording) then :failed
    elsif recording.import_status.in?(%w[pending processing]) then :importing
    # Of the segments rather than expected_entries_count, which queries the
    # lines: it can read a little short when a person's lines already cover
    # some segments.
    elsif recording.segments.present? then [:making_lines, "#{recording.dictionary_entries_count} of #{recording.segments.size}"]
    elsif recording.fotheidil_video_id.present? then [:transcribing, elapsed(recording.submitted_at)]
    else :waiting
    end
  end

  def failed?(recording)
    [recording.diarization_status, recording.import_status].include?("failed")
  end

  # "12 min", "3 h", "2 days" since abair.ie got the audio; nil when that
  # wasn't kept (recordings submitted before #294).
  def elapsed(submitted_at)
    since = parse_time(submitted_at)
    return unless since

    minutes = ((@now - since) / 60).floor.clamp(0..)
    if minutes < 60 then "#{minutes} min"
    elsif minutes < 48 * 60 then "#{minutes / 60} h"
    else "#{minutes / (24 * 60)} days"
    end
  end

  def parse_time(value)
    Time.iso8601(value) if value.present?
  rescue ArgumentError
    nil
  end
end
