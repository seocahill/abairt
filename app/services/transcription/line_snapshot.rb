# frozen_string_literal: true

module Transcription
  # A line as someone read it, to check before acting on what they read that
  # it hasn't changed since: its text, translation, times, speaker, credit,
  # confirmation, clip, supersession and when it was last updated.
  #
  #   LineSnapshot.of(entry)
  #   # => {"id" => 32143, "word_or_phrase" => "…", "region_start" => "146.73", …}
  #   LineSnapshot.mismatches(entry, {"word_or_phrase" => "…", "translation" => nil,
  #     "region_start" => "146.73", "region_end" => "148.78", "updated_at" => "2026-01-09T02:46:32.047Z"})
  #   # => [] when the entry still reads so, or the fields that differ
  module LineSnapshot
    # What a proposer passes back: the fields as get_dictionary_entry gives them.
    EXPECTED = %w[word_or_phrase translation region_start region_end updated_at].freeze

    module_function

    def of(entry)
      {
        "id" => entry.id,
        "voice_recording_id" => entry.voice_recording_id,
        "word_or_phrase" => entry.word_or_phrase,
        "translation" => entry.translation,
        "region_start" => seconds(entry.region_start),
        "region_end" => seconds(entry.region_end),
        "speaker_id" => entry.speaker_id,
        "translator_id" => entry.translator_id,
        "accuracy_status" => entry.accuracy_status,
        "media_blob_id" => entry.media.attachment&.blob_id,
        "superseded_by_id" => entry.superseded_by_id,
        "updated_at" => entry.updated_at&.utc&.iso8601(6)
      }
    end

    # The fields of `expected` the entry no longer has. Times compare to the
    # millisecond, and when it was updated too, which is all the JSON shows.
    def mismatches(entry, expected)
      expected = expected.to_h.stringify_keys
      EXPECTED.reject { |field| same?(field, entry, expected[field]) }
    end

    # The fields missing from `expected` (translation may be null, not left out).
    def missing(expected)
      EXPECTED - expected.to_h.stringify_keys.keys
    end

    def same?(field, entry, value)
      case field
      when "region_start", "region_end" then seconds(entry[field]) == seconds(value)
      when "updated_at" then milliseconds(entry.updated_at) == milliseconds(value)
      when "translation" then entry.translation.presence == value.presence
      else entry[field].to_s == value.to_s
      end
    end

    def seconds(value)
      return if value.blank?

      BigDecimal(value.to_s).round(PublishTiming::PRECISION).to_s("F")
    rescue ArgumentError
      value.to_s
    end

    def milliseconds(value)
      time = value.is_a?(String) ? Time.iso8601(value) : value
      time&.utc&.floor(3)
    rescue ArgumentError
      value
    end
  end
end
