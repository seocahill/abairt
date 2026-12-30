# frozen_string_literal: true

# A line the assistant proposed superseding by another line it repeats (a
# `supersede` candidate): both lines as they were proposed and as they are
# now, where it is in review, and who decided. Pass `params: {host: ...}` for
# the review page's URL.
class Mcp::SupersessionProposalSerializer
  include Alba::Resource

  SHOWN = %w[word_or_phrase translation region_start region_end translator_id accuracy_status superseded_by_id updated_at].freeze

  attribute :proposal_id, &:id
  attribute :duplicate_entry_id, &:dictionary_entry_id
  attribute :retained_entry_id, &:retained_entry_id

  attribute :voice_recording_id do |candidate|
    candidate.transcription_run.voice_recording_id
  end

  # pending: waiting for a person. accepted: the line is superseded.
  # dismissed: a person kept both (see review_note). reverted: undone.
  attribute :status, &:status

  attribute :duplicate_as_proposed do |candidate|
    candidate.entry_snapshot.slice(*SHOWN)
  end

  attribute :duplicate_now do |candidate|
    Transcription::LineSnapshot.of(candidate.dictionary_entry).slice(*SHOWN)
  end

  attribute :retained_as_proposed do |candidate|
    candidate.retained_entry_snapshot.slice(*SHOWN)
  end

  attribute :retained_now do |candidate|
    Transcription::LineSnapshot.of(candidate.retained_entry).slice(*SHOWN)
  end

  attribute :evidence, &:evidence
  attribute :review_note, &:review_note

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

  attribute :undone_by do |candidate|
    candidate.reverted_by&.name
  end

  attribute :undone_at do |candidate|
    candidate.reverted_at&.iso8601
  end

  attribute :review_url do |candidate|
    Rails.application.routes.url_helpers.transcription_run_url(candidate.transcription_run_id, host: params[:host], port: nil, anchor: "transcription_candidate_#{candidate.id}")
  end
end
