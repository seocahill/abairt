# frozen_string_literal: true

# One line of a recording, compact: what get_dictionary_entry's `lines_around` carries so the
# assistant has the local context of an entry without the whole recording.
class Mcp::LineSerializer
  include Alba::Resource

  attributes :id

  attribute :irish, &:word_or_phrase
  attribute :english, &:translation
  attribute :start do |entry|
    entry.region_start&.to_f
  end

  attribute :end do |entry|
    entry.region_end&.to_f
  end

  attribute :speaker do |entry|
    entry.speaker&.name
  end

  attribute :checked, &:confirmed?
end
