# frozen_string_literal: true

# New times the assistant proposed for a line (a `retime` candidate): the
# times it was proposed against, the proposed ones, what the line has now,
# where it is in review, and who decided. Pass `params: {host: ...}` for the
# review page's URL.
class Mcp::RetimeProposalSerializer
  include Alba::Resource

  attribute :proposal_id, &:id
  attribute :entry_id, &:dictionary_entry_id

  attribute :voice_recording_id do |candidate|
    candidate.transcription_run.voice_recording_id
  end

  # pending: waiting for a person. accepted: in use. dismissed: a person kept
  # the times it had (see review_note). reverted: used, then undone.
  attribute :status, &:status

  attribute :times_before do |candidate|
    {start: candidate.previous_region_start.to_f, end: candidate.previous_region_end.to_f}
  end

  attribute :proposed_times do |candidate|
    {start: candidate.region_start.to_f, end: candidate.region_end.to_f}
  end

  attribute :current_times do |candidate|
    entry = candidate.dictionary_entry
    {start: entry.region_start&.to_f, end: entry.region_end&.to_f}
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
