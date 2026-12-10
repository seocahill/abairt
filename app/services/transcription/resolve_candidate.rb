# frozen_string_literal: true

module Transcription
  # A person's decision on one candidate: use it ("accepted", through
  # AcceptCandidate) or keep the current line ("dismissed", with an optional
  # note on why). Shared by the review page and the admin assistant edits page.
  #
  #   error = Transcription::ResolveCandidate.call(candidate, by: user, status: "dismissed", note: "the speaker says 'ag'")
  #   # => nil, or why nothing was changed
  class ResolveCandidate
    def self.call(candidate, by:, status:, current_text: nil, note: nil)
      case status
      when "accepted"
        service = AcceptCandidate.new(candidate, by:, current_text:)
        service.error unless service.call
      when "dismissed"
        return if candidate.dismiss(by:, note:)

        candidate.errors.full_messages.to_sentence.presence || "This line has already been #{candidate.status}."
      else
        "Choose whether to use the new text or keep the current one."
      end
    end
  end
end
