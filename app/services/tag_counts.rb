# frozen_string_literal: true

# A taggable model's tags with their counts, most used first, cached for ten
# minutes (#208). Counting every tagging took about two thirds of the dictionary
# page's server time, and the counts only change when someone tags something.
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

  def initialize(model)
    @model = model
  end

  def call
    pairs.map { |name, count| Tag.new(name:, taggings_count: count) }
  end

  def cache_key = ["tag_counts", @model.name]

  private

  def pairs
    Rails.cache.fetch(cache_key, expires_in: EXPIRES_IN) do
      @model.tag_counts_on(:tags).order(taggings_count: :desc).pluck(:name, :taggings_count)
    end
  end
end
