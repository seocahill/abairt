# frozen_string_literal: true

# The unchecked lines of a recording, in the order they are heard.
#
# Plain Ruby so it can be tried from the console:
#   CheckQueue.new(VoiceRecording.find(207)).current
class CheckQueue
  def initialize(recording)
    @recording = recording
  end

  # The line asked for if it is still unchecked, otherwise the first one left.
  def current(entry_id = nil)
    queue.find_by(id: entry_id) || queue.first
  end

  # The next unchecked line after this one, wrapping round to the start.
  def following(entry)
    queue.where("region_start > :start OR (region_start = :start AND id > :id)", start: entry.region_start, id: entry.id).first || queue.where.not(id: entry.id).first
  end

  # The unchecked line before this one, wrapping round to the end.
  def preceding(entry)
    before = queue.where("region_start < :start OR (region_start = :start AND id < :id)", start: entry.region_start, id: entry.id)
    before.last || queue.where.not(id: entry.id).last
  end

  # From the start of the line `around` lines before this one to the end of the
  # line `around` after it, checked or not, so it can be heard in context.
  #   CheckQueue.new(recording).context(entry) # => [12.4, 31.0]
  def context(entry, around: 2)
    LineContext.new([@recording.id]).around(entry, lines: around)
  end

  # This line with the ones heard just before and after it, checked or not,
  # for the list beside the line being checked (flag redesign).
  #   CheckQueue.new(recording).nearby(entry) # => [line 6, line 7, line 8, *entry*, line 10, …]
  def nearby(entry, before: 3, after: 5)
    lines = @recording.dictionary_entries.active.reorder(:region_start, :id)
    earlier = lines.where("region_start < :start OR (region_start = :start AND id < :id)", start: entry.region_start, id: entry.id)
    later = lines.where("region_start > :start OR (region_start = :start AND id > :id)", start: entry.region_start, id: entry.id)
    earlier.reverse_order.limit(before).to_a.reverse + [entry] + later.limit(after).to_a
  end

  def remaining
    @remaining ||= queue.count
  end

  def total
    @total ||= @recording.dictionary_entries.active.count
  end

  private

  def queue
    @recording.dictionary_entries.active.unconfirmed_accuracy.includes(:speaker, media_attachment: :blob).reorder(:region_start, :id)
  end
end
