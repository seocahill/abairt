# frozen_string_literal: true

# The changes to entries' Irish that came from the admin MCP assistant, for an
# admin to check: ones it applied itself ("mcp") and its suggestions a person
# used ("mcp_suggestion"). Each is a PaperTrail version, which keeps the state
# before the change; the state after it is the next version's snapshot, or the
# entry as it is now.
#
#   edits = AssistantEdits.new(recording_id: 209, on: Date.current)
#   edits.versions                     # => the versions, newest first (a relation, for paging)
#   AssistantEdits.rows(edits.versions.limit(50))  # => [AssistantEdits::Row, ...]
class AssistantEdits
  KINDS = {
    "applied" => Transcription::CorrectAsr::VIA,
    "accepted" => Transcription::SuggestCorrection::VIA_ACCEPTED
  }.freeze

  # context: where to play the line from to hear the lines around it, or nil.
  Row = Data.define(:version, :entry, :before, :after, :translation_before, :by, :context) do
    def current
      entry&.word_or_phrase
    end

    # The entry still reads as this change left it, so restoring the version
    # before it undoes exactly this change and nothing later.
    def unchanged_since?
      entry.present? && current == after
    end

    # Nobody has touched the English since the Irish under it was changed.
    def translation_unchanged?
      entry.present? && entry.translation.to_s == translation_before.to_s
    end

    def kind
      KINDS.key(version.via)
    end
  end

  def self.rows(versions)
    versions = versions.to_a
    return [] if versions.empty?

    entries = DictionaryEntry.where(id: versions.map(&:item_id))
      .includes({voice_recording: {media_attachment: :blob}}, {entry_notes: :user}, media_attachment: :blob).index_by(&:id)
    later = PaperTrail::Version.where(item_type: "DictionaryEntry", item_id: entries.keys)
      .where("id > ?", versions.map(&:id).min).order(:id).group_by(&:item_id)

    people = User.where(id: versions.map(&:whodunnit).compact).index_by { |user| user.id.to_s }
    context = LineContext.new(entries.values.map(&:voice_recording_id).uniq)

    versions.map do |version|
      entry = entries[version.item_id]
      row(version, entry, later.fetch(version.item_id, []), people[version.whodunnit], entry && context.around(entry))
    end
  end

  def self.row(version, entry, later, by, context)
    following = later.find { |other| other.id > version.id }
    after = following ? following.object&.dig("word_or_phrase") : entry&.word_or_phrase
    Row.new(version:, entry:, before: version.object&.dig("word_or_phrase"), after:,
      translation_before: version.object&.dig("translation"), by:, context:)
  end
  private_class_method :row

  def initialize(recording_id: nil, on: nil, kind: nil)
    @recording_id = recording_id.presence
    @on = on
    @kind = kind.presence
  end

  def versions
    scope = PaperTrail::Version.where(item_type: "DictionaryEntry", via: @kind ? KINDS.fetch(@kind) : KINDS.values)
    scope = scope.where(item_id: DictionaryEntry.where(voice_recording_id: @recording_id).select(:id)) if @recording_id
    scope = scope.where(created_at: @on.all_day) if @on
    scope.order(id: :desc)
  end

  # The assistant's suggestions still waiting for a person (the "waiting"
  # tab). They change nothing until used, so they have no version: each is a
  # pending candidate in the recording's open assistant run, newest first.
  #
  #   AssistantEdits.new(recording_id: 209).waiting  # => a relation, for paging
  def waiting
    scope = TranscriptionCandidate.pending.differs.where(transcription_run: TranscriptionRun.assistant.ready)
    scope = scope.where(dictionary_entry_id: DictionaryEntry.where(voice_recording_id: @recording_id).select(:id)) if @recording_id
    scope = scope.where(created_at: @on.all_day) if @on
    scope.order(id: :desc)
  end

  # context: as on Row.
  Waiting = Data.define(:candidate, :entry, :context)

  def self.waiting_rows(candidates)
    candidates = candidates.includes(dictionary_entry: [{voice_recording: {media_attachment: :blob}}, {entry_notes: :user}, {media_attachment: :blob}]).to_a
    context = LineContext.new(candidates.filter_map { |candidate| candidate.dictionary_entry&.voice_recording_id }.uniq)
    candidates.map do |candidate|
      entry = candidate.dictionary_entry
      Waiting.new(candidate:, entry:, context: entry && context.around(entry))
    end
  end

  # Recordings with any of the assistant's edits or suggestions waiting, for
  # the filter, newest first.
  def self.recordings
    ids = PaperTrail::Version.where(item_type: "DictionaryEntry", via: KINDS.values).select(:item_id)
    waiting = TranscriptionRun.assistant.awaiting_review.select(:voice_recording_id)
    VoiceRecording.where(id: DictionaryEntry.where(id: ids).select(:voice_recording_id)).or(VoiceRecording.where(id: waiting)).order(id: :desc)
  end
end
