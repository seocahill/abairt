require "test_helper"

# Flag f258_a11y_basics: page language, titles, skip link, the phone menu,
# headings, names and labels (#258).
class A11yBasicsTest < ActionDispatch::IntegrationTest
  setup do
    @recording = voice_recordings(:one)
    @speaker = users(:one)
    @line = DictionaryEntry.create!(voice_recording: @recording, speaker: @speaker, owner: @speaker,
      word_or_phrase: dictionary_entries(:one).word_or_phrase, translation: dictionary_entries(:one).translation,
      region_start: 1.0, region_end: 2.0)
    @untranslated = DictionaryEntry.create!(voice_recording: @recording, speaker: @speaker, owner: @speaker,
      word_or_phrase: dictionary_entries(:two).word_or_phrase, translation: "", region_start: 3.0, region_end: 4.0)
  end

  teardown { Flipper.disable(:f258_a11y_basics) }

  test "flag off: pages keep today's single title and no language, skip link or menu attributes" do
    Flipper.disable(:f258_a11y_basics)
    get voice_recordings_url
    assert_response :success
    assert_select "html[lang]", false
    assert_select "title", text: "Abairt - Recordings of Mayo Irish"
    assert_select "a[href='#main']", false
    assert_select "main#main", false
    assert_select "button[aria-controls='site-menu']", false
    assert_select "#site-menu", false
    assert_select "[inert]", false
    assert_select "[data-drawer-target='closeButton']", false
    assert_select "main.focus\\:outline-hidden", false
    assert_select "h5", text: "Menu"
    assert_select "h1", false
    assert_select "label[for='search']", false
  end

  test "flag off: recording lines carry no lang attributes" do
    Flipper.disable(:f258_a11y_basics)
    get voice_recording_url(@recording)
    assert_response :success
    assert_select "[lang]", false
    assert_select "title", text: "Abairt - Recordings of Mayo Irish"
  end

  test "flag off: sign in keeps its own title and h2" do
    Flipper.disable(:f258_a11y_basics)
    get login_url
    assert_select "title", text: "Abairt"
    assert_select "h1", false
    assert_select "h2", text: /Sign in to your account/
  end

  test "flag on: every page has lang en, a skip link first and a focusable main" do
    Flipper.enable(:f258_a11y_basics)
    [home_url, voice_recordings_url, voice_recording_url(@recording), dictionary_entries_url, users_url,
      user_url(@speaker), tags_voice_recordings_url, login_url, translator_leaderboard_index_url].each do |url|
      get url
      assert_response :success, url
      assert_select "html[lang='en']", 1, url
      assert_select "body > a:first-child[href='#main']", text: "Skip to content"
      assert_select "main#main[tabindex='-1']", 1, url
    end
  end

  test "flag on: each page gets its own title" do
    Flipper.enable(:f258_a11y_basics)
    {
      voice_recordings_url => "Recordings · Abairt",
      voice_recording_url(@recording) => "#{@recording.title} · Abairt",
      dictionary_entries_url => "Dictionary · Abairt",
      users_url => "Speakers · Abairt",
      user_url(@speaker) => "#{@speaker.name} · Abairt",
      tags_voice_recordings_url => "Tags · Abairt",
      login_url => "Sign in · Abairt",
      translator_leaderboard_index_url => "Translators · Abairt",
      home_url => "Abairt - Recordings of Mayo Irish"
    }.each do |url, title|
      get url
      assert_select "title", {text: title}, url
    end
  end

  test "flag on: titles with apostrophes and ampersands are escaped once" do
    Flipper.enable(:f258_a11y_basics)
    @recording.update_column(:title, %(Tom & Jerry's "test"))
    get voice_recording_url(@recording)
    assert_includes response.body, "<title>Tom &amp; Jerry&#39;s &quot;test&quot; · Abairt</title>"
    assert_select "title", text: %(Tom & Jerry's "test" · Abairt)
  end

  test "flag on: a recording card without a title has no empty lang link" do
    Flipper.enable(:f258_a11y_basics)
    @recording.update_column(:title, "")
    get voice_recordings_url
    assert_select "#recordings-container a[lang]", false
  end

  test "flag on: a recording without a title falls back to Recording" do
    Flipper.enable(:f258_a11y_basics)
    @recording.update_column(:title, "")
    get voice_recording_url(@recording)
    assert_select "title", text: "Recording · Abairt"
    assert_select "h1", text: "Recording"
  end

  test "flag on: the phone menu button is named and controls an inert dialog" do
    Flipper.enable(:f258_a11y_basics)
    get voice_recordings_url
    assert_select "button[aria-label='Menu'][aria-expanded='false'][aria-controls='site-menu'][data-drawer-target='button']"
    assert_select "#site-menu[role='dialog'][aria-modal='true'][aria-label='Menu'][inert]"
    assert_select "#site-menu button[data-drawer-target='closeButton']", text: "Close menu"
    assert_select "#site-menu h5", false
    assert_select "#site-menu p", text: "Menu"
  end

  test "flag on: one h1 on each listed page" do
    Flipper.enable(:f258_a11y_basics)
    Flipper.enable(:f82_moment_links)
    [voice_recordings_url, dictionary_entries_url, users_url, login_url, voice_recording_url(@recording)].each do |url|
      get url
      assert_select "h1", {count: 1}, url
    end
  ensure
    Flipper.disable(:f82_moment_links)
  end

  test "flag on: recording lines mark Irish ga and English en, with no empty lang element" do
    Flipper.enable(:f258_a11y_basics)
    get voice_recording_url(@recording)
    assert_select "#dictionary_entry_#{@line.id} p[lang='ga']", text: @line.word_or_phrase
    assert_select "#dictionary_entry_#{@line.id} p[lang='en']", text: @line.translation
    assert_select "#dictionary_entry_#{@untranslated.id} p[lang='ga']", text: @untranslated.word_or_phrase
    assert_select "#dictionary_entry_#{@untranslated.id} p[lang='en']", false
    assert_select "h1[lang='ga']", text: @recording.title
    css_select("[lang]").each { |node| assert node.text.strip.present?, "empty #{node.name}[lang]" }
  end

  test "flag on: line play buttons and player controls are named" do
    Flipper.enable(:f258_a11y_basics)
    get voice_recording_url(@recording)
    assert_select "#dictionary_entry_#{@line.id} button[aria-label='Play this line']"
    assert_select "label[for='waveform-speed']", text: "Speed"
    assert_select "select#waveform-speed"
    assert_select "input[type='range'][aria-label='Zoom waveform']"
  end

  test "flag on: recordings list names its play buttons and map button and labels its filters" do
    Flipper.enable(:f258_a11y_basics)
    get voice_recordings_url(view: "map")
    assert_select "[data-card-player-target='button'][aria-label='Play']"
    assert_select "button[aria-label='Show map']"
    assert_select "label.sr-only[for='search']", text: "Search"
    assert_select "label.sr-only[for='dialect']", text: "Dialect"
    assert_select "label.sr-only[for='order']", text: "Sort by"
    assert_select "h1.sr-only", text: "Recordings"
    assert_select "#recordings-container h2 a[lang='ga']", text: @recording.title
  end

  test "flag on: speakers list labels its filters and names the map button" do
    Flipper.enable(:f258_a11y_basics)
    get users_url
    assert_select "label.sr-only[for='search']", text: "Search"
    assert_select "label.sr-only[for='dialect']", text: "Dialect"
    assert_select "button[aria-label='Show map']"
    assert_select "h1.sr-only", text: "Speakers"
  end

  test "flag on: dictionary audio buttons are named and entries marked by language" do
    Flipper.enable(:f258_a11y_basics)
    entry = @line
    entry.media.attach(io: StringIO.new("fake audio"), filename: "line.mp3", content_type: "audio/mpeg")
    get dictionary_entries_url(show_all: "1")
    assert_select "#dictionary_entry_#{entry.id} button[aria-label='Play']"
    assert_select "#dictionary_entry_#{entry.id} p[lang='ga']", text: entry.word_or_phrase
    assert_select "label.sr-only[for='search']", text: "Search"
    assert_select "h1", text: "Dictionary Entries"
  end

  test "flag on: home buttons are a step darker and inline links underlined" do
    Flipper.enable(:f258_a11y_basics)
    get home_url
    assert_select "a.bg-blue-500", false
    assert_select "a.bg-blue-600", minimum: 3
    assert_select "p a.text-purple-600.underline", minimum: 1
    assert_select "a.text-purple-600.hover\\:underline", false
  end

  test "flag off: home keeps today's colours" do
    Flipper.disable(:f258_a11y_basics)
    get home_url
    assert_select "a.bg-blue-500", minimum: 3
    assert_select "a.text-purple-600.underline", false
  end
end
