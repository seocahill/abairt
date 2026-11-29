# frozen_string_literal: true

# The tags a taggable model uses, most used first, cached for ten minutes
# (#208). Counting every tagging took about two thirds of the dictionary page's
# server time, and the counts only change when someone tags something.
#
# The count is the tag's taggings_count, as the pages showed before: its total
# across everything tagged with it, not only this model's records.
#
# The cache holds plain [name, count] pairs, never Active Record objects, and
# hands back small value objects that the views and acts-as-taggable-on's
# tag_cloud helper read like tags (name, taggings_count).
#
#   TagCounts.new(DictionaryEntry).call
#   # => [#<data TagCounts::Tag name="seanchas", taggings_count=42>, ...]
#   TagCounts.new(VoiceRecording).call.first(15) # the 15 most used
class TagCounts
  Tag = Data.define(:name, :taggings_count)

  EXPIRES_IN = 10.minutes
  # When the list expires, one request recounts while the others keep the old list.
  RACE_CONDITION_TTL = 10.seconds

  def initialize(model)
    @model = model
  end

  def call
    pairs.map { |name, count| Tag.new(name:, taggings_count: count) }
  end

  def cache_key = ["tag_counts", @model.name]

  private

  def pairs
    Rails.cache.fetch(cache_key, expires_in: EXPIRES_IN, race_condition_ttl: RACE_CONDITION_TTL) do
      @model.tag_counts_on(:tags).order(taggings_count: :desc).pluck(:name, :taggings_count)
    end
  end
end
