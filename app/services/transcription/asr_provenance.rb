# frozen_string_literal: true

module Transcription
  # Whether an entry's Irish is still exactly what the machine heard, with no
  # person's work on it, so an assistant may correct it without overwriting
  # anyone. Anything that cannot be shown to be untouched counts as touched:
  # an entry is never cleared just because it is unconfirmed.
  #
  # It is untouched when all of these hold:
  # - it is not confirmed now, and its history shows it never was;
  # - no speaker has been sent it to check, and its Fotheidil segment is not
  #   marked checked;
  # - its history shows no change to the Irish, other than the machine first
  #   filling in a blank line (translation-only changes are fine);
  # - its history is whole (see `history_refusal`);
  # - its Irish is the raw ASR output kept for it: an AsrHypothesis, or, for
  #   Fotheidil imports from before those were kept, the one unchecked source
  #   segment with its id, whose text still reads the same.
  #
  # PaperTrail here keeps only the state before each change (there is no
  # object_changes column), so the state after a change is the next version's
  # snapshot, or the entry as it is now.
  #
  #   provenance = Transcription::AsrProvenance.new(DictionaryEntry.find(id))
  #   provenance.untouched?  # => false
  #   provenance.refusal     # => "Its Irish has been edited before: ..."
  #   provenance.evidence    # => :asr_hypothesis, :fotheidil_segment or nil
  class AsrProvenance
    TRACKED = %w[word_or_phrase translation accuracy_status].freeze

    # The smallest `limit:` PaperTrail once had on entries. An entry with no
    # create version (made before every version was kept) and this many
    # versions may have had older ones pruned.
    PRUNED_FROM = 5

    def initialize(entry)
      @entry = entry
    end

    def untouched?
      refusal.nil?
    end

    def refusal
      return @refusal if defined?(@refusal)

      @refusal = find_refusal
    end

    def evidence
      return @evidence if defined?(@evidence)

      @evidence = find_evidence
    end

    private

    attr_reader :entry

    def find_refusal
      return "It has no Irish to correct." if text.blank?
      return "It is confirmed." if entry.confirmed?
      return "A speaker has been sent it to check." if entry.segment_prompts.exists?
      return "Its source segment was checked by a person." if source_segments.any? { |segment| segment["checked"].to_s == "true" }

      history_refusal || evidence_refusal
    end

    def history_refusal
      return "Its version history cannot be read, so its provenance is unknown." if versions.any? { |version| version.event != "create" && snapshot(version).nil? }
      return "It has been deleted and restored, so its provenance is unknown." if versions.any? { |version| version.event == "destroy" }
      return "It was confirmed before." if states.any? { |state| confirmed?(state) }
      return "Its version history may have been pruned, so its provenance is unknown." if pruned?
      return "Its version history has gaps, so its provenance is unknown." if hidden_changes?

      irish_edit_refusal
    end

    # The only change to the Irish allowed is the machine (no whodunnit)
    # filling in a line that was blank, once. Anything else is a person's edit,
    # or one nobody can account for.
    def irish_edit_refusal
      filled = false
      changes.each do |before, after, whodunnit|
        next if before["word_or_phrase"] == after["word_or_phrase"]
        return "Its Irish has been edited before: there is an earlier version to compare." if filled || before["word_or_phrase"].present? || whodunnit.present?

        filled = true
      end
      nil
    end

    def evidence_refusal
      return if evidence

      "Its Irish cannot be matched to the raw ASR output, so it may not be the machine's."
    end

    def find_evidence
      hypotheses = entry.asr_hypotheses.to_a
      return :asr_hypothesis if hypotheses.any? { |hypothesis| same_text?(hypothesis.text) }
      return if hypotheses.any? # raw output kept, and the Irish is not it

      :fotheidil_segment if legacy_segment_matches?
    end

    def legacy_segment_matches?
      segment = source_segments.sole if source_segments.one?
      segment && segment["checked"] == false && same_text?(segment["text"])
    end

    def source_segments
      @source_segments ||=
        if entry.region_id.blank? || entry.voice_recording.nil?
          []
        else
          Array(entry.voice_recording.segments).select { |segment| segment.is_a?(Hash) && segment["id"].to_s == entry.region_id.to_s }
        end
    end

    # Every change PaperTrail recorded: [state before, state after, whodunnit].
    def changes
      @changes ||= updates.each_with_index.map do |version, index|
        after = updates[index + 1] ? snapshot(updates[index + 1]) : current_state
        [snapshot(version), after, version.whodunnit]
      end
    end

    # PaperTrail only writes an update version when a tracked field changes,
    # so one whose state before and after read the same hides changes that
    # were never recorded (the old config skipped a user's repeated edits).
    def hidden_changes?
      changes.any? do |before, after, _|
        keys = TRACKED & before.keys & after.keys
        keys.all? { |key| normalize(key, before[key]) == normalize(key, after[key]) }
      end
    end

    def pruned?
      versions.none? { |version| version.event == "create" } && updates.size >= PRUNED_FROM
    end

    def states
      updates.map { |version| snapshot(version) } + [current_state]
    end

    def confirmed?(state)
      normalize("accuracy_status", state["accuracy_status"]) == "confirmed"
    end

    # Snapshots may hold the enum's database value (1) or its name ("confirmed").
    def normalize(key, value)
      return value unless key == "accuracy_status"
      return DictionaryEntry.accuracy_statuses.key(value.to_i) if value.to_s.match?(/\A\d+\z/)

      value.to_s
    end

    def snapshot(version)
      object = version.object
      object = JSON.parse(object) if object.is_a?(String)
      object if object.is_a?(Hash) && object.key?("word_or_phrase")
    rescue JSON::ParserError
      nil
    end

    def current_state
      entry.attributes.slice(*TRACKED)
    end

    def updates
      @updates ||= versions.select { |version| version.event == "update" }
    end

    def versions
      @versions ||= entry.versions.reorder(:id).to_a
    end

    def text
      entry.word_or_phrase.to_s.strip
    end

    def same_text?(other)
      other.to_s.strip == text
    end
  end
end
