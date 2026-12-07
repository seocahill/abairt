require "test_helper"

# #207: the recordings list filters with id subqueries instead of joining every
# line, so it answers quickly, lists each recording once and counts what you
# can scroll through. The recordings and order must be what they always were.
class RecordingsListTest < ActionDispatch::IntegrationTest
  ACAILL = "acaill"
  LAR = User.dialects.keys.fetch(3) # lár Chonnachta

  setup do
    ApplicationController.any_instance.stubs(:current_user).returns(users(:one))
    Flipper.disable(:f170_search_to_moment)

    @ana = speaker("Ana", ACAILL, :female)
    @bea = speaker("Bea", ACAILL, :male)
    @cal = speaker("Cal", LAR, :female)

    # Created in the future so they come first; best order differs from newest.
    @empty = recording("Empty tape", 5, [])
    @harbour = recording("Harbour story", 4, [@ana, @ana, @ana])
    @bog = recording("Bog walk", 3, [@bea, @cal])
    @fair = recording("Fair day", 2, [@cal])
    @mine = [@empty, @harbour, @bog, @fair]
  end

  test "each dialect, voice and order lists the same recordings in the same order as before" do
    {
      {} => [@empty, @harbour, @bog, @fair],
      {order: "oldest"} => [@fair, @bog, @harbour, @empty],
      {order: "best"} => [@harbour, @bog, @fair, @empty],
      {dialect: ACAILL} => [@harbour, @bog],
      {dialect: ACAILL, order: "oldest"} => [@bog, @harbour],
      {dialect: LAR, order: "best"} => [@bog, @fair],
      {voice: "female"} => [@harbour, @bog, @fair],
      {voice: "male", order: "best"} => [@bog],
      # Voice and dialect hold for one speaker together: Bog walk's Acaill
      # speaker is male and its female speaker is from Lár Chonnachta.
      {dialect: ACAILL, voice: "female"} => [@harbour]
    }.each do |filters, expected|
      get voice_recordings_url(view: "list", **filters)

      assert_response :success
      assert_equal expected.map(&:id), listed_ids & @mine.map(&:id), filters.inspect
    end
  end

  test "a recording with no lines is listed without a filter, never under a dialect or voice" do
    get voice_recordings_url(view: "list")
    assert_includes listed_ids, @empty.id

    get voice_recordings_url(view: "list", dialect: ACAILL)
    assert_not_includes listed_ids, @empty.id

    get voice_recordings_url(view: "list", voice: "male")
    assert_not_includes listed_ids, @empty.id
  end

  test "an unknown dialect or voice lists nothing and doesn't error" do
    get voice_recordings_url(view: "list", dialect: "atlantis")
    assert_response :success
    assert_empty listed_ids

    get voice_recordings_url(view: "list", voice: "robot", dialect: ACAILL)
    assert_response :success
    assert_empty listed_ids
  end

  test "search matches a title or a speaker's name, combined with tag, dialect and voice" do
    @harbour.update!(tag_list: "sea")
    @fair.update!(tag_list: "sea")

    {
      {search: "harbour"} => [@harbour],
      {search: "cal"} => [@bog, @fair],
      {search: "cal", dialect: ACAILL} => [],
      {search: "harbour", dialect: LAR} => [],
      {search: "a", tag: "sea", dialect: LAR, voice: "female"} => [@fair],
      {tag: "sea", dialect: ACAILL} => [@harbour],
      # A title match still needs a speaker, as it always has.
      {search: "empty"} => []
    }.each do |filters, expected|
      get voice_recordings_url(view: "list", **filters)

      assert_response :success
      assert_equal expected.map(&:id), listed_ids & @mine.map(&:id), filters.inspect
    end
  end

  test "search reaches the lines only with f170_search_to_moment on" do
    line = @fair.dictionary_entries.first
    line.update_columns(word_or_phrase: "lighthouse keeper")
    ActiveRecord::Base.connection.execute <<-SQL
      INSERT INTO fts_dictionary_entries(rowid, translation, word_or_phrase) VALUES (#{line.id}, NULL, 'lighthouse keeper');
    SQL

    get voice_recordings_url(view: "list", search: "lighthouse")
    assert_empty listed_ids

    Flipper.enable(:f170_search_to_moment)
    get voice_recordings_url(view: "list", search: "lighthouse")
    assert_equal [@fair.id], listed_ids
    assert_select "a[href='#{voice_recording_path(@fair, t: line.region_start.to_f)}']"
  ensure
    Flipper.disable(:f170_search_to_moment)
  end

  test "the count is the number you can scroll through, and later pages keep the filter without repeats" do
    dialect = User.dialects.keys.fetch(4)
    speakers = [speaker("Dan", dialect, :male), speaker("Eve", dialect, :female)]
    # Every one ties on line count, so best order has to break ties itself.
    many = 17.times.map { |i| recording("Tape #{i}", 1, speakers) }

    get voice_recordings_url(view: "list", dialect: dialect, order: "best")
    assert_select "input[name=search][placeholder=?]", "Search 17 recordings..."
    first_page = listed_ids
    assert_equal 15, first_page.size
    next_page = css_select("a[rel=next]").first["href"]
    assert_includes next_page, "dialect=#{CGI.escape(dialect)}"
    assert_includes next_page, "order=best"

    get next_page, headers: {"Accept" => "text/vnd.turbo-stream.html"}
    assert_response :success
    second_page = response.body.scan(%r{href="/voice_recordings/(\d+)"}).flatten.map(&:to_i).uniq

    assert_equal many.map(&:id).sort, (first_page + second_page).sort
    assert_empty first_page & second_page
  end

  # The map's pins pluck a few columns with their own small DISTINCT; this is
  # about the list's page and count.
  test "the list query is one subquery-filtered select, with no DISTINCT over whole rows or join of the lines" do
    whole_row_distinct = /SELECT DISTINCT "voice_recordings"\.\*|SELECT DISTINCT "voice_recordings"\."id", "voice_recordings"\."title", "voice_recordings"\."description"|COUNT\(DISTINCT|FROM \(SELECT DISTINCT/
    joined_page = /INNER JOIN "dictionary_entries".*LIMIT \? OFFSET \?/
    assert_no_queries_match(Regexp.union(whole_row_distinct, joined_page)) do
      get voice_recordings_url(view: "list", dialect: ACAILL, order: "best")
      get voice_recordings_url(view: "list", voice: "female", search: "a", tag: "sea")
      get voice_recordings_url(view: "list")
    end
    assert_queries_match(/WHERE "voice_recordings"\."id" IN \(SELECT "dictionary_entries"\."voice_recording_id"/) do
      get voice_recordings_url(view: "list", dialect: ACAILL)
    end
  end

  test "the cards' speakers are preloaded without reading every line" do
    assert_no_queries_match(/SELECT "dictionary_entries"\.\* FROM "dictionary_entries" WHERE "dictionary_entries"\."voice_recording_id" IN/) do
      get voice_recordings_url(view: "list")
    end
    assert_select "span", text: "Ana"
    assert_select "span", text: "Bea, Cal"
  end

  # The old joined eager load filtered the cards' speakers too; keep that.
  test "with a dialect, voice or name search the cards name the speakers it matched, as before" do
    get voice_recordings_url(view: "list", dialect: LAR)
    assert_equal "Cal", card_speakers(@bog)

    get voice_recordings_url(view: "list", voice: "male")
    assert_equal "Bea", card_speakers(@bog)

    get voice_recordings_url(view: "list", search: "bea")
    assert_equal "Bea", card_speakers(@bog)

    get voice_recordings_url(view: "list", search: "bog")
    assert_equal "Bea, Cal", card_speakers(@bog)
  end

  private

  def card_speakers(recording)
    card = css_select("h3 a[href='/voice_recordings/#{recording.id}']").first.ancestors("div.rounded-lg").first
    card.css("svg + span").first.text.strip
  end

  def speaker(name, dialect, voice)
    User.create!(name: name, email: "#{name.parameterize}@example.test", role: :speaker, dialect: dialect, voice: voice)
  end

  def recording(title, days_ahead, line_speakers)
    VoiceRecording.create!(title: title, owner: users(:one), duration_seconds: 60, created_at: days_ahead.days.from_now).tap do |rec|
      rec.media.attach(io: StringIO.new("fake audio"), filename: "#{title.parameterize}.mp3", content_type: "audio/mpeg")
      line_speakers.each_with_index do |who, i|
        rec.dictionary_entries.create!(speaker: who, owner: users(:one), region_start: i * 2, region_end: i * 2 + 1)
      end
      rec.reload
    end
  end

  def listed_ids
    css_select("h3 a[href^='/voice_recordings/']").map { |a| a["href"].split("/").last.to_i }
  end
end
