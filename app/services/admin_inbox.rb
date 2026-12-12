# frozen_string_literal: true

# What is waiting on a person, for the top of the admin home: the assistant's
# suggestions, re-transcriptions ready for review, sign-ups to approve and
# questions waiting for a speaker, each with how many and where to deal with
# them, plus the oldest suggestion so it can be answered without leaving.
#
#   inbox = AdminInbox.new
#   inbox.items.map { [_1.title, _1.count] } # => [["Assistant suggestions", 3], …]
#   inbox.next_suggestion                     # => #<data AssistantEdits::Waiting …> or nil
class AdminInbox
  Item = Data.define(:title, :count, :path, :description)

  def items
    routes = Rails.application.routes.url_helpers
    [
      Item.new("Assistant suggestions", suggestions.count, routes.admin_assistant_edits_path(kind: "waiting"),
        "Changes to the Irish the assistant wants a yes or no on."),
      Item.new("Re-transcriptions to review", TranscriptionRun.awaiting_review.count, routes.admin_transcription_runs_path(status: "ready"),
        "Fresh transcripts with lines that differ from the current ones."),
      Item.new("Sign-ups to approve", User.active.of_kind(:members).pending.count, routes.admin_users_path(kind: "members", pending: true),
        "New members waiting to be let in."),
      Item.new("Questions waiting", Question.waiting.count, routes.admin_questions_path(status: "waiting"),
        "Learners' questions not yet with a speaker.")
    ]
  end

  def waiting?
    items.any? { |item| item.count.positive? }
  end

  # The oldest suggestion still waiting, with its line and context.
  def next_suggestion
    candidate = suggestions.reorder(:id).first
    AssistantEdits.waiting_rows(TranscriptionCandidate.where(id: candidate.id)).first if candidate
  end

  private

  def suggestions
    @suggestions ||= AssistantEdits.new.waiting
  end
end
