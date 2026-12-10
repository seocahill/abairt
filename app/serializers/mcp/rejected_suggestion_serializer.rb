# frozen_string_literal: true

# One of the assistant's suggestions a person kept the current line over: what
# the line read, what was suggested, what it reads now, and why (when given).
class Mcp::RejectedSuggestionSerializer
  include Alba::Resource

  attribute :entry_id, &:dictionary_entry_id

  attribute :voice_recording_id do |candidate|
    candidate.transcription_run.voice_recording_id
  end

  attribute :suggested, &:word_or_phrase

  attribute :current do |candidate|
    candidate.dictionary_entry&.word_or_phrase
  end

  attribute :reason, &:review_note

  attribute :rejected_by do |candidate|
    candidate.resolved_by&.name
  end

  attribute :rejected_at do |candidate|
    candidate.resolved_at.iso8601
  end
end
