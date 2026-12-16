require "test_helper"

# MCP answers summarise a recording instead of carrying its segments, and page its lines (#281).
class RecordingPayloadTest < ActiveSupport::TestCase
  SEGMENTS = 565

  setup do
    @context = {user: users(:admin), host: "example.com"}
    @recording = voice_recordings(:one)
    @recording.dictionary_entries.destroy_all
    @recording.update!(diarization_data: {"segments" => long_segments})
    @lines = Array.new(250) do |n|
      DictionaryEntry.create!(voice_recording: @recording, speaker: users(:one), owner: users(:one),
        word_or_phrase: "phrase #{n}", translation: "line #{n}", region_start: n, region_end: n + 0.9)
    end
  end

  test "an entry in a long recording comes back in under 5 KB, with no segments" do
    result = call(GetDictionaryEntryTool, id: @lines[120].id)

    assert_operator JSON.generate(result).bytesize, :<, 5_000
    assert_no_segments result
    recording = result[:voice_recording]
    assert_equal SEGMENTS, recording[:segments_count]
    assert_match %r{\Ahttps?://example.com(:\d+)?/voice_recordings/#{@recording.id}\z}, recording[:url]
  end

  test "the recording counts its checked entries" do
    @lines.first(3).each { |line| line.update_columns(accuracy_status: DictionaryEntry.accuracy_statuses[:confirmed]) }

    assert_equal 3, call(GetDictionaryEntryTool, id: @lines[120].id).dig(:voice_recording, :checked_count)
    listed = call(ListVoiceRecordingsTool)[:recordings].find { |rec| rec[:id] == @recording.id }
    assert_equal 3, listed[:checked_count]
  end

  test "a list of 20 long recordings stays under 30 KB, counting checked entries in one query" do
    19.times do |n|
      VoiceRecording.create!(title: "Recording #{n}", owner: users(:one), diarization_data: {"segments" => long_segments})
    end

    result = nil
    queries = count_queries(/FROM "dictionary_entries"/) { result = call(ListVoiceRecordingsTool) }

    assert_equal 20, result[:count]
    assert_operator JSON.generate(result).bytesize, :<, 30_000
    assert_no_segments result
    assert_equal 2, queries, "the speakers preload and one grouped count of checked entries, whatever the page size"
  end

  test "get_voice_recording pages its entries in time order" do
    @lines[5].update_columns(region_start: 500) # out of creation order: sorts last

    first = call(GetVoiceRecordingTool, id: @recording.id)
    assert_equal 100, first[:entries].size
    assert_equal [0, 100, 250, 100], first.values_at(:offset, :limit, :entries_total, :next_offset)
    assert_equal (@lines.first(101) - [@lines[5]]).map(&:id), first[:entries].pluck(:id)
    assert_no_segments first

    second = call(GetVoiceRecordingTool, id: @recording.id, offset: 100)
    assert_equal @lines[101..200].map(&:id), second[:entries].pluck(:id)
    assert_equal 200, second[:next_offset]

    last = call(GetVoiceRecordingTool, id: @recording.id, offset: 200)
    assert_equal 50, last[:entries].size
    assert_equal @lines[5].id, last[:entries].last[:id]
    assert_nil last[:next_offset]
  end

  test "get_voice_recording loads a page's speakers and tags without a query per entry" do
    @lines.first(20).each { |line| line.update!(tag_list: ["sample"]) }

    small = count_queries(/FROM "(tags|taggings|users)"/) { call(GetVoiceRecordingTool, id: @recording.id, limit: 10) }
    large = count_queries(/FROM "(tags|taggings|users)"/) { call(GetVoiceRecordingTool, id: @recording.id, limit: 300) }

    assert_equal small, large
    assert_equal ["sample"], call(GetVoiceRecordingTool, id: @recording.id, limit: 1)[:entries].first[:tags]
  end

  test "entries with no start time come last in get_voice_recording" do
    @lines[0].update_columns(region_start: nil, region_end: nil)

    last = call(GetVoiceRecordingTool, id: @recording.id, offset: 200)[:entries]
    assert_equal @lines[0].id, last.last[:id]
  end

  test "get_voice_recording clamps the limit and treats a negative offset as 0" do
    result = call(GetVoiceRecordingTool, id: @recording.id, offset: -5, limit: 1_000)

    assert_equal [0, 300, nil], result.values_at(:offset, :limit, :next_offset)
    assert_equal 250, result[:entries].size
  end

  test "get_voice_recording of a recording with no segments or entries" do
    empty = VoiceRecording.create!(title: "Empty", owner: users(:one))

    result = call(GetVoiceRecordingTool, id: empty.id)

    assert_equal 0, result.dig(:recording, :segments_count)
    assert_equal [], result[:entries]
    assert_equal 0, result[:entries_total]
    assert_nil result[:next_offset]
  end

  test "lines_around are the 3 lines either side, in time order, from the same recording" do
    other = DictionaryEntry.create!(voice_recording: voice_recordings(:two), speaker: users(:one), owner: users(:one),
      word_or_phrase: "elsewhere", region_start: 120.5, region_end: 121, added_in_review: true)

    around = call(GetDictionaryEntryTool, id: @lines[120].id)[:lines_around]

    assert_equal (@lines[117..119] + @lines[121..123]).map(&:id), around.pluck(:id)
    refute_includes around.pluck(:id), other.id
    assert_equal({id: @lines[117].id, irish: "phrase 117", english: "line 117", start: 117.0, end: 117.9,
                  speaker: users(:one).name, checked: false}, around.first)
  end

  test "lines_around stop at the first and last lines" do
    assert_equal @lines[1..3].map(&:id), call(GetDictionaryEntryTool, id: @lines.first.id)[:lines_around].pluck(:id)
    assert_equal @lines[246..248].map(&:id), call(GetDictionaryEntryTool, id: @lines.last.id)[:lines_around].pluck(:id)
  end

  test "lines_around is empty for an entry with no recording or no times" do
    loose = DictionaryEntry.create!(speaker: users(:one), owner: users(:one), word_or_phrase: "no recording")
    untimed = DictionaryEntry.create!(voice_recording: @recording, speaker: users(:one), owner: users(:one),
      word_or_phrase: "no times")

    loose_result = call(GetDictionaryEntryTool, id: loose.id)
    assert_equal [], loose_result[:lines_around]
    assert_nil loose_result[:voice_recording]
    assert_equal [], call(GetDictionaryEntryTool, id: untimed.id)[:lines_around]
  end

  test "write tools answer without any segments" do
    entry = @lines[10]

    assert_no_segments call(SaveTranslationTool, id: entry.id, translation: "a new line")
    assert_no_segments call(SetEntryAccuracyTool, id: entry.id, status: "confirmed")
    assert_no_segments call(CreateDictionaryEntryTool, word_or_phrase: "new phrase", voice_recording_id: @recording.id)
  end

  private

  def long_segments
    Array.new(SEGMENTS) do |n|
      {"id" => format("%04d", n), "text" => "segment text placeholder for a long recording #{n}", "speaker" => "SPEAKER_00",
       "startTimeSeconds" => n.to_f, "endTimeSeconds" => n + 0.9, "checked" => false}
    end
  end

  def call(tool, **arguments)
    response = tool.call(**arguments, server_context: @context)
    assert_not response.error?, response.content.first[:text]
    JSON.parse(JSON.generate(response.structured_content), symbolize_names: true) # as it goes over the wire
  end

  def assert_no_segments(data)
    refute_includes JSON.generate(data), "\"segments\"", "found a segments key"
  end

  def count_queries(pattern)
    count = 0
    counter = ->(*, payload) { count += 1 if payload[:sql].match?(pattern) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
    count
  end
end
