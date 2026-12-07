# frozen_string_literal: true

# The recordings list (#207): which recordings a search, tag, voice and
# dialect select, in which order, and which speakers their cards name.
# Filters are id subqueries (see VoiceRecording's scopes), so there is no
# DISTINCT and a count is the number you can scroll through.
#
#   list = RecordingList.new(dialect: "acaill", order: "best")
#   page = list.recordings.limit(15).to_a
#   list.preload_speakers(page)
#   page.first.speakers # => the Acaill speakers, as the card shows them
#
# `lines` is a subquery of matching entries' voice_recording_id, given when
# search reaches the lines (flag f170_search_to_moment).
class RecordingList
  # Ties fall back to id so infinite scroll's pages never overlap.
  ORDERS = {
    "newest" => {created_at: :desc, id: :desc},
    "oldest" => {created_at: :asc, id: :asc},
    "best" => {dictionary_entries_count: :desc, id: :desc}
  }.freeze

  def initialize(search: nil, tag: nil, voice: nil, dialect: nil, order: nil, lines: nil)
    @search = search.presence
    @tag = tag.presence
    @voice = voice.presence
    @dialect = dialect.presence
    @order = ORDERS.fetch(order, ORDERS["newest"])
    @lines = lines
  end

  def recordings
    records = VoiceRecording.all
    if @search
      records = records.matching(@search, speakers: speakers, lines: @lines)
    elsif speaker_filter?
      records = records.spoken_by(speakers)
    end
    records = records.with_tag(@tag) if @tag
    records.order(@order)
  end

  # The cards name the speakers the filter matched, as they always have: with
  # a dialect or voice, only those speakers; a recording found only by a
  # speaker's name, only the speakers with that name. Filtered cards list them
  # by id, as the old joined query did for dialect and search (its order for a
  # voice filter followed no rule); unfiltered, in order of speech.
  def preload_speakers(recordings)
    shown = (@search || speaker_filter?) ? speakers.order(:id) : speakers
    recordings = recordings.to_a
    if @search
      titled = VoiceRecording.where(id: recordings.map(&:id)).titled(@search, lines: @lines).ids
      named, recordings = recordings.partition { |recording| titled.exclude?(recording.id) }
      preload(named, shown.named_like(@search))
    end
    preload(recordings, shown)
  end

  private

  def speaker_filter?
    @voice || @dialect
  end

  # Voice and dialect apply to one speaker together, as they always have: a
  # recording is listed when one of its speakers has both. An unknown value
  # becomes IS NULL, and neither column is ever NULL, so it lists nothing.
  def speakers
    speakers = User.all
    speakers = speakers.where(voice: User.voices[@voice]) if @voice
    speakers = speakers.where(dialect: User.dialects[@dialect]) if @dialect
    speakers
  end

  def preload(recordings, speakers)
    ActiveRecord::Associations::Preloader.new(records: recordings, associations: :speakers, scope: speakers).call
  end
end
