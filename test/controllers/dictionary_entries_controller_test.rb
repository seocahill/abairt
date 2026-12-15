require "test_helper"

class DictionaryEntriesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @dictionary_entry = dictionary_entries(:one)
    ApplicationController.any_instance.stubs(:current_user).returns(users(:one))
  end

  test "should get index" do
    get dictionary_entries_url
    assert_response :success
  end

  test "should search index" do
    setup_search
    get dictionary_entries_url, params: {search: "chaoí"}, as: :json
    assert_response :success
    json_response = JSON.parse(response.body)

    assert_equal 1, json_response.length
    assert_equal "Cén chaoi gur éirigh leat", json_response[0]["word_or_phrase"]
    # Add more assertions as needed
  end

  test "should get new" do
    get new_dictionary_entry_url
    assert_response :success
  end

  test "should create dictionary_entry" do
    assert_difference("DictionaryEntry.count") do
      post dictionary_entries_url, params: {dictionary_entry: {"speaker_id" => "Seán Ó Cillín", "word_or_phrase" => "An té nach ndeanfaidh a ghraithe in am, bíonn sé ina phleist", "translation" => "The person who doesn't tend to their work in time is foolish", "tag_list" => "seanchas"}}
    end

    assert_redirected_to dictionary_entries_url
  end

  test "should show dictionary_entry" do
    get dictionary_entry_url(@dictionary_entry)
    assert_response :success
  end

  test "history marks the assistant's changes for admins only" do
    entry = DictionaryEntry.create!(word_or_phrase: "orig", user_id: users(:one).id)
    PaperTrail.request(whodunnit: users(:admin).id.to_s, controller_info: {via: "mcp"}) { entry.update!(word_or_phrase: "second") }

    ApplicationController.any_instance.stubs(:admin_user?).returns(true)
    get dictionary_entry_url(entry)
    assert_select "tbody tr td", "#{users(:admin).name} (by the assistant)"

    ApplicationController.any_instance.stubs(:admin_user?).returns(false)
    get dictionary_entry_url(entry)
    assert_select "tbody tr td", users(:admin).name
    assert_no_match(/by the assistant/, response.body)
  end

  test "history names the admin, not system, for a translation saved through the assistant" do
    SaveTranslationTool.call(id: @dictionary_entry.id, translation: "Saved by the assistant", server_context: {user: users(:admin), host: "example.com"})

    ApplicationController.any_instance.stubs(:admin_user?).returns(true)
    get dictionary_entry_url(@dictionary_entry)
    assert_select "tbody tr td", "#{users(:admin).name} (by the assistant)"
    assert_select "tbody tr td", text: "system", count: 0

    ApplicationController.any_instance.stubs(:admin_user?).returns(false)
    get dictionary_entry_url(@dictionary_entry)
    assert_select "tbody tr td", users(:admin).name
  end

  test "history lists only edits, numbered from 0, even with a creation version" do
    entry = DictionaryEntry.create!(word_or_phrase: "orig", user_id: users(:one).id)
    entry.update!(word_or_phrase: "second")
    get dictionary_entry_url(entry)
    assert_response :success
    assert_select "tbody tr", 1
    assert_select "tbody tr td:first-child", "0"
  end

  test "should get edit" do
    users(:one).update_columns(role: User.roles[:teacher])
    get edit_dictionary_entry_url(@dictionary_entry)
    assert_response :success
  end

  test "should update dictionary_entry" do
    users(:one).update_columns(role: User.roles[:teacher])
    patch dictionary_entry_url(@dictionary_entry), params: {dictionary_entry: {translation: @dictionary_entry.translation, word_or_phrase: @dictionary_entry.word_or_phrase}}
    assert_redirected_to dictionary_entry_url(@dictionary_entry)
  end

  test "should destroy dictionary_entry" do
    assert_difference("DictionaryEntry.count", -1) do
      delete dictionary_entry_url(@dictionary_entry)
    end

    assert_redirected_to dictionary_entries_url
  end

  test "lists tags most used first, with counts, and a label that matches the list" do
    tag_entries

    get dictionary_entries_url

    assert_response :success
    assert_select "[data-tag-filter-target='tag']" do |links|
      assert_equal [["seanfhocal", "2"], ["aimsir", "1"]], links.map { |link| link.css("span").map { |span| span.text.strip } }
    end
    assert_select "span", text: "2 tags"
  end

  test "no tags shows 0 tags" do
    ActsAsTaggableOn::Tagging.delete_all

    get dictionary_entries_url

    assert_response :success
    assert_select "span", text: "0 tags"
    assert_select "[data-tag-filter-target='tag']", count: 0
  end

  test "choosing a tag filters the list and highlights the tag" do
    tag_entries

    get dictionary_entries_url(tag: "aimsir")

    assert_response :success
    assert_select "a.bg-blue-50[data-tag-filter-target='tag'] span", text: "aimsir"
    assert_select "a.bg-blue-50[data-tag-filter-target='tag']", count: 1
    assert_select "span", text: "Filtered by: aimsir"
  end

  test "with a warm cache, page, search and scroll requests don't recount tags" do
    tag_entries
    Rails.stubs(:cache).returns(ActiveSupport::Cache::MemoryStore.new)
    get dictionary_entries_url

    [dictionary_entries_url, dictionary_entries_url(search: "leat"), dictionary_entries_url(page: 2)].each do |url|
      assert_empty tag_count_queries { get url }, url
    end
    assert_select "span", text: "2 tags"
  end

  test "CSV and JSON requests don't count tags" do
    tag_entries

    assert_empty tag_count_queries { get dictionary_entries_url(format: :csv) }
    assert_empty tag_count_queries { get dictionary_entries_url(format: :json) }
  end

  private

  def tag_entries
    dictionary_entries(:one).tap { |entry| entry.tag_list.add("seanfhocal", "aimsir") }.save!
    dictionary_entries(:two).tap { |entry| entry.tag_list.add("seanfhocal") }.save!
  end

  # acts-as-taggable-on's tag_counts_on groups taggings into "tags_count".
  def tag_count_queries(&block)
    queries = []
    callback = ->(*, payload) { queries << payload[:sql] if payload[:sql].include?("tags_count") }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record", &block)
    queries
  end

  def setup_search
    ActiveRecord::Base.connection.execute <<-SQL
       -- Bulk insert existing data
      INSERT INTO fts_dictionary_entries(rowid, translation, word_or_phrase)
      SELECT id, translation, word_or_phrase
      FROM dictionary_entries;
    SQL
  end
end
