# frozen_string_literal: true

# One of the assistant's suggestions (a candidate in an assistant run) as the
# assistant sees it: what it would change, why, where it is in review and how
# it was decided. Pass `params: {host: ...}` for the review page's URL.
#
# `kind` is "text" (new Irish for a line), "times" (new times for a line) or
# "supersede" (a line that repeats another, to be superseded by it).
class Mcp::SuggestionSerializer
  include Alba::Resource

  KINDS = {"differs" => "text", "retime" => "times", "supersede" => "supersede"}.freeze

  attribute :suggestion_id, &:id

  attribute :kind do |candidate|
    KINDS.fetch(candidate.kind, candidate.kind)
  end

  attribute :entry_id, &:dictionary_entry_id

  attribute :voice_recording_id do |candidate|
    candidate.transcription_run.voice_recording_id
  end

  attribute :status, &:status

  # A confirmed line can't be changed: it is deconfirmed first (set_entry_accuracy).
  attribute :entry_confirmed do |candidate|
    candidate.dictionary_entry&.confirmed? || false
  end

  attribute :text do |candidate|
    next unless candidate.differs?

    {current: candidate.dictionary_entry&.word_or_phrase, suggested: candidate.word_or_phrase}
  end

  attribute :times do |candidate|
    next unless candidate.retime?

    entry = candidate.dictionary_entry
    {proposed_against: {start: candidate.previous_region_start.to_f, end: candidate.previous_region_end.to_f},
     proposed: {start: candidate.region_start.to_f, end: candidate.region_end.to_f},
     current: {start: entry.region_start&.to_f, end: entry.region_end&.to_f}}
  end

  attribute :supersede do |candidate|
    next unless candidate.supersede?

    {retained_entry_id: candidate.retained_entry_id, duplicate_text: candidate.dictionary_entry.word_or_phrase,
     retained_text: candidate.retained_entry.word_or_phrase}
  end

  attribute :evidence, &:evidence
  attribute :review_note, &:review_note

  attribute :suggested_at do |candidate|
    candidate.created_at&.iso8601
  end

  attribute :decided_by do |candidate|
    candidate.resolved_by&.name
  end

  attribute :decided_at do |candidate|
    candidate.resolved_at&.iso8601
  end

  # "assistant" when accepted through accept_suggestion, "review page" otherwise.
  attribute :decided_through do |candidate|
    next if candidate.pending?

    (candidate.resolved_via == TranscriptionCandidate::VIA_ASSISTANT) ? "assistant" : "review page"
  end

  attribute :review_url do |candidate|
    Rails.application.routes.url_helpers.transcription_run_url(candidate.transcription_run_id, host: params[:host], port: nil, anchor: "transcription_candidate_#{candidate.id}")
  end
end
