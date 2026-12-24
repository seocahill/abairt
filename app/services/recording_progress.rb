# frozen_string_literal: true

# Where the transcription stands, recording by recording, for the admin's
# Recordings page and inbox: how many lines, how many a native speaker has
# checked, how many voices are still unnamed, and the latest re-transcription.
# A fixed number of grouped queries, however many recordings.
#
#   RecordingProgress.recordings("needs_checking")  # most unchecked lines first
#   progress = RecordingProgress.new(recordings)
#   progress.for(recording) # => #<data Row lines: 133, checked: 0, unnamed: 2, run: nil>
#   RecordingProgress.overall # => #<data Row lines: 52722, checked: 4210, …>
class RecordingProgress
  Row = Data.define(:lines, :checked, :unnamed, :run) do
    def unchecked = lines - checked
    def percent = lines.zero? ? 0 : (checked * 100.0 / lines).floor
    def done? = lines.positive? && unchecked.zero?
  end

  FILTERS = %w[needs_checking unnamed_speakers all].freeze

  UNCHECKED_LINES = <<~SQL.squish
    (SELECT COUNT(*) FROM dictionary_entries
     WHERE dictionary_entries.voice_recording_id = voice_recordings.id
     AND dictionary_entries.accuracy_status = 0
     AND dictionary_entries.superseded_by_id IS NULL)
  SQL

  # The recordings a filter shows, the most unchecked lines first.
  def self.recordings(filter = "needs_checking", search: nil)
    scope = VoiceRecording.all
    scope = scope.where("voice_recordings.title LIKE ?", "%#{VoiceRecording.sanitize_sql_like(search)}%") if search.present?
    scope = case filter
    when "needs_checking" then scope.where(id: DictionaryEntry.active.unconfirmed_accuracy.select(:voice_recording_id))
    when "unnamed_speakers" then scope.where(id: unnamed_lines.select(:voice_recording_id))
    else scope
    end
    scope.order(Arel.sql("#{UNCHECKED_LINES} DESC"), id: :desc)
  end

  def self.unnamed_lines
    DictionaryEntry.active.joins(:speaker).merge(User.temporary)
  end

  # Every line in the corpus: how many, and how many checked.
  def self.overall
    Row.new(lines: DictionaryEntry.active.count, checked: DictionaryEntry.active.confirmed_accuracy.count, unnamed: 0, run: nil)
  end

  def initialize(recordings)
    @ids = recordings.map(&:id)
  end

  def for(recording)
    id = recording.id
    Row.new(lines: lines[id].to_i, checked: checked[id].to_i, unnamed: unnamed[id].to_i, run: runs[id])
  end

  private

  def entries = DictionaryEntry.active.where(voice_recording_id: @ids)

  def lines = @lines ||= entries.group(:voice_recording_id).count

  def checked = @checked ||= entries.confirmed_accuracy.group(:voice_recording_id).count

  def unnamed
    @unnamed ||= self.class.unnamed_lines.where(voice_recording_id: @ids)
      .group(:voice_recording_id).distinct.count(:speaker_id)
  end

  def runs = @runs ||= latest_runs

  def latest_runs
    latest = TranscriptionRun.where(voice_recording_id: @ids).group(:voice_recording_id).maximum(:id)
    TranscriptionRun.where(id: latest.values).index_by(&:voice_recording_id)
  end
end
