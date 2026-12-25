# frozen_string_literal: true

# What is waiting on a person, for the admin's inbox: the assistant's
# suggestions, re-transcriptions ready for review, sign-ups to approve and
# recordings abair.ie couldn't finish (#295), each with how many and where to
# deal with them, plus the next suggestion so it can be answered without
# leaving.
#
#   inbox = AdminInbox.new
#   inbox.items.map { [_1.title, _1.count] } # => [["Assistant suggestions", 3], …]
#   inbox.count                               # => 4, everything waiting
#   inbox.next_suggestion                     # => #<data AssistantEdits::Waiting …> or nil
#   inbox.next_suggestion(after: 41)          # the next one after 41, for Skip
class AdminInbox
  Item = Data.define(:title, :count, :path, :description)

  def items = @items ||= build_items

  def count = items.sum(&:count)

  # The oldest suggestion still waiting (or the oldest after a skipped one),
  # with its line and context.
  def next_suggestion(after: nil)
    candidate = suggestions.where(id: (after.to_i + 1)..).reorder(:id).first
    AssistantEdits.waiting_rows(TranscriptionCandidate.where(id: candidate.id)).first if candidate
  end

  private

  def build_items
    routes = Rails.application.routes.url_helpers
    [
      Item.new("Assistant suggestions", suggestions.count, routes.admin_assistant_edits_path(kind: "waiting"),
        "Changes to the Irish the assistant wants a yes or no on."),
      Item.new("Re-transcriptions to review", TranscriptionRun.awaiting_review.count, routes.admin_transcription_runs_path(status: "ready"),
        "Fresh transcripts with lines that differ from the current ones."),
      Item.new("Sign-ups to approve", User.active.of_kind(:members).pending.count, routes.admin_users_path(kind: "members", pending: true),
        "New members waiting to be let in."),
      Item.new("Processing problems", RecordingPipeline.failed.count, routes.admin_recordings_path(show: "processing"),
        "Recordings abair.ie couldn't finish.")
    ]
  end

  def suggestions
    @suggestions ||= AssistantEdits.new.waiting
  end
end
