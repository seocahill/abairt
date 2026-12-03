require "test_helper"

class TagCountsTest < ActiveSupport::TestCase
  setup do
    tag(dictionary_entries(:one), "seanfhocal", "aimsir")
    tag(dictionary_entries(:two), "seanfhocal")
    tag(voice_recordings(:one), "comhrá")
  end

  test "matches tag_counts_on: same tags, same order, same counts" do
    expected = DictionaryEntry.tag_counts_on(:tags).order(taggings_count: :desc).map { |tag| [tag.name, tag.taggings_count] }

    result = TagCounts.new(DictionaryEntry).call

    assert_equal expected, result.map { |tag| [tag.name, tag.taggings_count] }
    assert_equal "seanfhocal", result.first.name
    assert_equal 2, result.first.taggings_count
  end

  test "lists only the tags the model uses" do
    assert_equal ["comhrá"], TagCounts.new(VoiceRecording).call.map(&:name)
  end

  test "no tags at all is an empty list" do
    ActsAsTaggableOn::Tagging.delete_all

    assert_equal [], TagCounts.new(DictionaryEntry).call
  end

  test "a warm cache runs no query on taggings" do
    with_memory_store do
      TagCounts.new(DictionaryEntry).call

      queries = sql_during { TagCounts.new(DictionaryEntry).call }

      assert_empty queries.grep(/taggings/i)
    end
  end

  test "dictionary entries and recordings are cached under different keys" do
    with_memory_store do
      assert_not_equal TagCounts.new(DictionaryEntry).cache_key, TagCounts.new(VoiceRecording).cache_key
      assert_equal ["seanfhocal", "aimsir"], TagCounts.new(DictionaryEntry).call.map(&:name)
      assert_equal ["comhrá"], TagCounts.new(VoiceRecording).call.map(&:name)
    end
  end

  test "a new tag appears once the cache expires, within ten minutes" do
    with_memory_store do
      TagCounts.new(DictionaryEntry).call
      tag(dictionary_entries(:two), "nua")

      assert_not_includes TagCounts.new(DictionaryEntry).call.map(&:name), "nua"

      travel(TagCounts::EXPIRES_IN + 1.second) do
        assert_includes TagCounts.new(DictionaryEntry).call.map(&:name), "nua"
      end
    end
  end

  test "Redis being down counts the tags directly instead of failing" do
    store = ActiveSupport::Cache::RedisCacheStore.new(url: "redis://127.0.0.1:1", connect_timeout: 0.1, reconnect_attempts: 0)
    Rails.stubs(:cache).returns(store)

    assert_equal %w[seanfhocal aimsir], TagCounts.new(DictionaryEntry).call.map(&:name)
  end

  test "caches plain values, not Active Record objects" do
    with_memory_store do |store|
      TagCounts.new(DictionaryEntry).call

      assert_equal [["seanfhocal", 2], ["aimsir", 1]], store.read(TagCounts.new(DictionaryEntry).cache_key)
    end
  end

  test "works with the tag_cloud helper" do
    helper = Object.new.extend(ActsAsTaggableOn::TagsHelper)
    classes = []

    helper.tag_cloud(TagCounts.new(DictionaryEntry).call, %w[css1 css2 css3]) { |_tag, css| classes << css }

    assert_equal %w[css3 css2], classes
  end

  private

  def tag(record, *names)
    record.tag_list.add(*names)
    record.save!
  end

  def with_memory_store
    store = ActiveSupport::Cache::MemoryStore.new
    Rails.stubs(:cache).returns(store)
    yield store
  end

  def sql_during(&block)
    queries = []
    callback = ->(*, payload) { queries << payload[:sql] }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record", &block)
    queries
  end
end
