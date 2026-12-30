# frozen_string_literal: true

# A line of new ASR text from a transcription run (#133), waiting for a person
# to accept or dismiss it.
#
# `differs`: it lines up with a current entry and its text is different.
# `new_segment`: it lines up with no current entry. It keeps the segment's
# Fotheidil id and speaker label so it can later be added as an entry the same
# way the import pipeline does.
# `timing`: the entry has no times (its text was typed in or copied from
# elsewhere) and the new transcription says where it is spoken. The region is
# the proposed time; the text stays the entry's own.
# `retime`: the entry has times, and the admin MCP assistant thinks they are
# wrong (Transcription::ProposeRetime). The region is the proposed time; the
# previous region is the time the assistant saw, which the entry must still
# have when a person uses it. Using it publishes the new times and a new clip
# together (Transcription::PublishTiming); it can be undone, which puts the
# previous times and clip back. Never accepted in bulk.
# `supersede`: the entry repeats `retained_entry`, an earlier line of the
# same recording, and the admin MCP assistant thinks it should be superseded
# by it (Transcription::ProposeSupersession). The region is the entry's own
# times, for ordering. The snapshots are both lines as the assistant read
# them, which they must still be when a person accepts it
# (Transcription::AcceptSupersession). Accepting changes nothing but the
# entry's superseded_by; it can be undone (RevertSupersession). Never
# accepted in bulk.
#
# Nothing here changes an entry: accepting goes through the entry's own
# versioned update.
#
# `resolved_via` is "mcp" when the admin told their assistant to accept it
# (accept_suggestion), and null when it was decided on the review page.
#
# `review_note` is why a person kept the current line instead (optional), so
# the assistant can look up its rejected suggestions and learn from them
# (list_rejected_suggestions).
class TranscriptionCandidate < ApplicationRecord
  belongs_to :transcription_run
  belongs_to :dictionary_entry, optional: true
  belongs_to :resolved_by, class_name: "User", optional: true
  belongs_to :reverted_by, class_name: "User", optional: true
  belongs_to :previous_media_blob, class_name: "ActiveStorage::Blob", optional: true
  belongs_to :media_blob, class_name: "ActiveStorage::Blob", optional: true
  belongs_to :retained_entry, class_name: "DictionaryEntry", optional: true

  enum :kind, {differs: 0, new_segment: 1, timing: 2, retime: 3, supersede: 4}
  enum :status, {pending: 0, accepted: 1, dismissed: 2, reverted: 3}

  # Accepted by the admin's assistant, on the admin's word (accept_suggestion).
  VIA_ASSISTANT = "mcp"

  validates :word_or_phrase, presence: true, unless: -> { retime? || supersede? }
  validates :region_start, numericality: {greater_than_or_equal_to: 0}
  validates :region_end, numericality: true
  validates :dictionary_entry, presence: true, if: -> { differs? || timing? || retime? || supersede? }
  validates :previous_region_start, :previous_region_end, :evidence, presence: true, if: :retime?
  validates :retained_entry, :entry_snapshot, :retained_entry_snapshot, :evidence, presence: true, if: :supersede?
  validates :evidence, length: {maximum: EntryNote::MAX_LENGTH}
  validates :reverted_by, :reverted_at, presence: true, if: :reverted?
  validates :dictionary_entry_id, uniqueness: {scope: [:transcription_run_id, :kind]}, allow_nil: true
  validates :resolved_by, :resolved_at, presence: true, unless: :pending?
  validates :resolved_by, :resolved_at, absence: true, if: :pending?
  validates :review_note, length: {maximum: EntryNote::MAX_LENGTH}
  validates :resolved_via, inclusion: {in: [VIA_ASSISTANT]}, allow_nil: true
  validate :ends_after_it_starts
  validate :entry_from_the_same_recording
  validate :within_the_recording, if: :retime?
  validate :retained_entry_from_the_same_recording, if: :supersede?

  scope :in_time_order, -> { order(:region_start, :id) }
  # The assistant's suggestions: every candidate in an assistant run.
  scope :suggestions, -> { where(transcription_run: TranscriptionRun.assistant) }
  # What "Accept all" covers: differing lines on entries nobody has confirmed.
  scope :acceptable_in_bulk, -> { pending.differs.joins(:dictionary_entry).merge(DictionaryEntry.unconfirmed_accuracy) }

  scope :timing_in_bulk, -> { pending.timing }
  # The assistant's suggestions a person kept the current line over, newest first.
  scope :rejected_suggestions, -> { dismissed.differs.where(transcription_run: TranscriptionRun.assistant).order(resolved_at: :desc, id: :desc) }

  # The ids, among `entries`, of those whose Irish was replaced by an accepted
  # candidate and still reads so, while their translation has stayed as it was
  # then and nobody has confirmed the line since.
  def self.stale_translation_entry_ids(entries)
    accepted.differs.where(dictionary_entry: entries)
      .joins(:dictionary_entry)
      .merge(DictionaryEntry.unconfirmed_accuracy)
      .where("dictionary_entries.word_or_phrase = transcription_candidates.word_or_phrase")
      .where("dictionary_entries.translation = transcription_candidates.translation_at_acceptance")
      .where.not(translation_at_acceptance: [nil, ""])
      .distinct
      .pluck(:dictionary_entry_id)
      .to_set
  end

  # The new text reads the same as the entry's, but for case or punctuation.
  def cosmetic?
    differs? && Transcription::Text.cosmetic_difference?(dictionary_entry.word_or_phrase, word_or_phrase)
  end

  def dismiss(by:, note: nil)
    return false unless pending?

    update(status: :dismissed, resolved_by: by, resolved_at: Time.current, review_note: note.to_s.strip.presence)
  end

  private

  def ends_after_it_starts
    return if region_start.blank? || region_end.blank?

    errors.add(:region_end, "must be after the start") unless region_end > region_start
  end

  # The recording's length is known (from ffprobe on import), so a time past
  # its end is a mistake, and an unknown length can't be checked.
  def within_the_recording
    return if region_end.blank? || transcription_run.blank?

    duration = transcription_run.voice_recording.duration_seconds.to_f
    if duration <= 0
      errors.add(:base, "The recording's length is unknown, so new times can't be checked against it")
    elsif region_end > duration
      errors.add(:region_end, "is past the end of the recording (#{duration.round(3)} seconds)")
    end
  end

  def retained_entry_from_the_same_recording
    return if retained_entry.blank? || transcription_run.blank?
    return if retained_entry.voice_recording_id == transcription_run.voice_recording_id

    errors.add(:retained_entry, "must belong to the run's recording")
  end

  def entry_from_the_same_recording
    return if dictionary_entry.blank? || transcription_run.blank?
    return if dictionary_entry.voice_recording_id == transcription_run.voice_recording_id

    errors.add(:dictionary_entry, "must belong to the run's recording")
  end
end
