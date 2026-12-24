# frozen_string_literal: true

module TranscriptionRunsHelper
  # A word-level comparison of an entry's current Irish and a re-transcription's
  # new text: the current text with the words that go marked, and the new text
  # with the words that come in marked. Returns [current_html, new_html].
  def word_diff(current, fresh)
    before = []
    after = []
    Diff::LCS.sdiff(current.to_s.split, fresh.to_s.split).each do |change|
      changed = !change.unchanged?
      before << word_marked(change.old_element, :del, changed:) if change.old_element
      after << word_marked(change.new_element, :ins, changed:) if change.new_element
    end
    [safe_join(before, " "), safe_join(after, " ")]
  end

  # "2 lines differ, 1 new, 3 need times" for a run's pending candidates, or
  # "2 suggestions" for the assistant's.
  def pending_candidates_summary(run)
    counts = run.pending_counts
    return pluralize(counts.values.sum, "suggestion") if run.assistant?

    differs = counts.fetch("differs", 0)
    parts = ["#{pluralize(differs, "line")} #{(differs == 1) ? "differs" : "differ"}", "#{counts.fetch("new_segment", 0)} new"]
    parts << "#{counts["timing"]} #{(counts["timing"] == 1) ? "needs" : "need"} times" if counts["timing"].to_i.positive?
    parts.to_sentence(two_words_connector: ", ", last_word_connector: ", ")
  end

  # The recording's audio, which the candidate's play button clips to its time.
  def transcription_run_audio_url(recording)
    return unless recording.media.attached?

    url_for(recording.audio_track.attached? ? recording.audio_track : recording.media)
  end

  # A time to the hundredth of a second, "1:02.35": a retime can move a line
  # by less than a second, which format_duration would round away.
  def precise_time(seconds)
    return "–" if seconds.nil?

    minutes, rest = seconds.to_f.divmod(60)
    format("%d:%05.2f", minutes, rest)
  end

  # How far a retime moves a line's start, "+3.40s" or "-0.75s".
  def time_shift(from, to)
    format("%+.2fs", to.to_f - from.to_f)
  end

  # The recording's timed lines that are shown (not superseded), for the
  # lines around each retime and the lines heard at the same time as a line
  # proposed for superseding. One query for the whole page, and none when the
  # page has neither.
  def retime_context_lines(recording, candidates)
    return [] unless candidates.any? { |candidate| candidate.retime? || candidate.supersede? }

    recording.dictionary_entries.active.timed.order(:region_start, :id).select(:id, :region_start, :region_end, :word_or_phrase, :accuracy_status).to_a
  end

  # The lines nearest where a retime would put its line: `around` either side
  # of its proposed start, in time order, without the line itself.
  def retime_neighbours(candidate, lines, around: 2)
    others = lines.reject { |line| line.id == candidate.dictionary_entry_id }
    index = others.index { |line| line.region_start >= candidate.region_start } || others.size
    others[[index - around, 0].max...(index + around)]
  end

  def overlaps_retime?(line, candidate)
    line.region_start < candidate.region_end && line.region_end > candidate.region_start
  end

  # The other shown lines heard while a line proposed for superseding plays:
  # what the read-along shows there now, besides the two lines compared.
  def heard_at_the_same_time(candidate, lines)
    lines.reject { |line| [candidate.dictionary_entry_id, candidate.retained_entry_id].include?(line.id) }
      .select { |line| overlaps_retime?(line, candidate) }
  end

  # The run's other retimes and supersessions over the same stretch of the
  # recording, so dependent proposals are decided together, one by one.
  def proposals_at_the_same_time(candidate, candidates)
    candidates.select do |other|
      other.id != candidate.id && (other.retime? || other.supersede?) &&
        [other.region_start..other.region_end, (other.previous_region_start..other.previous_region_end if other.retime?)].compact
          .any? { |span| span.begin < candidate.region_end && span.end > candidate.region_start }
    end
  end

  private

  def word_marked(word, tag_name, changed:)
    return word unless changed

    content_tag(tag_name, word, class: (tag_name == :del) ? "bg-red-100 text-red-800 rounded-sm px-0.5" : "bg-green-100 text-green-800 rounded-sm px-0.5 no-underline")
  end
end
