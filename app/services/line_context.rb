# frozen_string_literal: true

# Where to play a line from so it is heard in context: from the start of the
# line `around` lines before it to the end of the line `around` after it,
# checked or not. Loads the times of every line in the recordings given in
# one query, so a page of lines across recordings costs one query.
#
#   LineContext.new([recording.id]).around(entry)            # => [12.4, 31.0]
#   LineContext.new([recording.id]).around(entry, lines: 1)  # => [15.0, 24.2]
#   LineContext.new([recording.id]).neighbour_ids(entry)     # => [101, 102, 104, 105]
class LineContext
  def initialize(recording_ids)
    @lines = DictionaryEntry.active.where(voice_recording_id: recording_ids)
      .where.not(region_start: nil).where.not(region_end: nil)
      .order(:region_start, :id).pluck(:voice_recording_id, :id, :region_start, :region_end)
      .group_by(&:first)
  end

  # nil for a line with no times.
  def around(entry, lines: 2)
    return if entry.region_start.nil? || entry.region_end.nil?

    timeline, at = locate(entry)
    return [entry.region_start.to_f, entry.region_end.to_f] unless at

    span = timeline[[at - lines, 0].max..at + lines]
    [span.map { |_, _, start, _| start }.min.to_f, span.map(&:last).max.to_f]
  end

  # Ids of the timed lines either side of the entry in its recording, in time
  # order, without the entry itself. Fewer at the ends; never wraps around.
  # Empty for a line with no times.
  def neighbour_ids(entry, lines: 3)
    timeline, at = locate(entry)
    return [] unless at

    timeline[[at - lines, 0].max..at + lines].map(&:second) - [entry.id]
  end

  private

  # The entry's recording timeline and the entry's place in it (nil when untimed).
  def locate(entry)
    timeline = @lines.fetch(entry.voice_recording_id, [])
    [timeline, timeline.index { |_, id, _, _| id == entry.id }]
  end
end
