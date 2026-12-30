# frozen_string_literal: true

require "test_helper"

# Covers the Streamable HTTP MCP endpoint: bearer-token authorization and tool invocation.
class McpEndpointTest < ActionDispatch::IntegrationTest
  def setup
    @admin = users(:admin)
    @application = Doorkeeper::Application.create!(
      name: "Test MCP Client",
      redirect_uri: "https://claude.ai/api/mcp/auth_callback",
      scopes: "mcp",
      confidential: false
    )
    @token = token_for(@admin)
  end

  def token_for(user)
    Doorkeeper::AccessToken.create!(
      application: @application,
      resource_owner_id: user.id,
      scopes: "mcp",
      expires_in: 2.hours
    )
  end

  test "unauthenticated requests get a 401 pointing at the resource metadata" do
    post "/mcp", params: rpc("tools/list"), headers: json_headers

    assert_response :unauthorized
    assert_match %r{resource_metadata="http://www\.example\.com/\.well-known/oauth-protected-resource"},
      response.headers["WWW-Authenticate"]
  end

  test "an invalid token is rejected" do
    post "/mcp", params: rpc("tools/list"), headers: json_headers("Bearer not-a-real-token")
    assert_response :unauthorized
  end

  test "a non-admin token is rejected" do
    non_admin = token_for(users(:one)) # teacher, not admin
    post "/mcp", params: rpc("tools/list"), headers: json_headers("Bearer #{non_admin.token}")
    assert_response :unauthorized
  end

  test "lists the full abairt tool surface for an authorized admin" do
    post "/mcp", params: rpc("tools/list"), headers: json_headers("Bearer #{@token.token}")
    assert_response :success

    tool_names = mcp_result(response).fetch("tools").pluck("name")
    %w[search_dictionary_entries get_dictionary_entry list_recent_transcriptions
      context_search get_voice_recording list_voice_recordings list_speakers get_speaker
      list_tags
      save_translation save_transcription create_dictionary_entry set_entry_accuracy tag_entry
      append_entry_note rerun_abair_asr].each do |name|
      assert_includes tool_names, name
    end
  end

  READ_ONLY_TOOLS = %w[search_dictionary_entries get_dictionary_entry list_recent_transcriptions context_search
    get_voice_recording list_voice_recordings get_speaker list_speakers list_tags list_locations get_location
    list_rejected_suggestions list_retime_proposals list_supersession_proposals list_pending_suggestions].freeze
  IDEMPOTENT_WRITES = %w[save_translation set_entry_accuracy tag_entry update_location save_transcription propose_retime propose_supersession].freeze
  OTHER_WRITES = %w[create_dictionary_entry create_location append_entry_note accept_suggestion].freeze

  test "tools/list gives every tool a title and annotations saying whether it only reads" do
    post "/mcp", params: rpc("tools/list"), headers: json_headers("Bearer #{@token.token}")
    assert_response :success

    tools = mcp_result(response).fetch("tools").index_by { |tool| tool["name"] }
    assert_equal (READ_ONLY_TOOLS + ["rerun_abair_asr"] + IDEMPOTENT_WRITES + OTHER_WRITES).sort, tools.keys.sort
    assert tools.values.all? { |tool| tool["title"].present? }, "every tool has a title"

    read = {"readOnlyHint" => true, "destructiveHint" => false, "idempotentHint" => true, "openWorldHint" => false}
    READ_ONLY_TOOLS.each { |name| assert_equal read, tools.fetch(name)["annotations"], name }
    assert_equal read.merge("openWorldHint" => true), tools.fetch("rerun_abair_asr")["annotations"]

    write = {"readOnlyHint" => false, "destructiveHint" => false, "openWorldHint" => false}
    IDEMPOTENT_WRITES.each { |name| assert_equal write.merge("idempotentHint" => true), tools.fetch(name)["annotations"], name }
    OTHER_WRITES.each { |name| assert_equal write.merge("idempotentHint" => false), tools.fetch(name)["annotations"], name }

    assert_equal "Save a translation", tools.fetch("save_translation")["title"]
  end

  test "a translation saved over /mcp is recorded against the admin, through the assistant" do
    entry = dictionary_entries(:one)

    post "/mcp",
      params: rpc("tools/call", name: "save_translation", arguments: {id: entry.id, translation: "Over the wire"}),
      headers: json_headers("Bearer #{@token.token}")
    assert_response :success

    version = entry.versions.last
    assert_equal [@admin.id.to_s, AssistantAttribution::VIA_TOOL], [version.whodunnit, version.via]
  end

  test "accept_suggestion takes a batch over /mcp and answers for each one" do
    post "/mcp",
      params: rpc("tools/call", name: "accept_suggestion", arguments: {suggestions: [{suggestion_id: 0}, {suggestion_id: -1, current_text: "x"}]}),
      headers: json_headers("Bearer #{@token.token}")
    assert_response :success

    payload = JSON.parse(mcp_result(response).fetch("content").first.fetch("text"))
    assert_equal [0, 2], payload.values_at("accepted", "refused")
    assert_equal [0, -1], payload["results"].pluck("suggestion_id")
  end

  test "get_dictionary_entry exposes the entry audio blob url" do
    entry = dictionary_entries(:one)
    entry.media.attach(io: StringIO.new("audio"), filename: "entry.mp3", content_type: "audio/mpeg")

    post "/mcp",
      params: rpc("tools/call", name: "get_dictionary_entry", arguments: {id: entry.id}),
      headers: json_headers("Bearer #{@token.token}")
    assert_response :success

    payload = JSON.parse(mcp_result(response).fetch("content").first.fetch("text"))
    assert_match %r{/rails/active_storage/blobs/.+/entry\.mp3}, payload["audio_url"]
  end

  test "get_voice_recording exposes media and audio_track blob urls" do
    recording = voice_recordings(:one)
    recording.media.attach(io: StringIO.new("video"), filename: "clip.mp4", content_type: "video/mp4")
    recording.audio_track.attach(io: StringIO.new("audio"), filename: "clip.mp3", content_type: "audio/mpeg")

    post "/mcp",
      params: rpc("tools/call", name: "get_voice_recording", arguments: {id: recording.id}),
      headers: json_headers("Bearer #{@token.token}")
    assert_response :success

    rec = JSON.parse(mcp_result(response).fetch("content").first.fetch("text")).fetch("recording")
    assert_match %r{/rails/active_storage/blobs/.+/clip\.mp4}, rec["media_url"]
    assert_match %r{/rails/active_storage/blobs/.+/clip\.mp3}, rec["audio_track_url"]
  end

  test "reads expose unconfirmed drafts" do
    draft = dictionary_entries(:one) # unconfirmed

    post "/mcp",
      params: rpc("tools/call", name: "get_dictionary_entry", arguments: {id: draft.id}),
      headers: json_headers("Bearer #{@token.token}")
    assert_response :success

    payload = JSON.parse(mcp_result(response).fetch("content").first.fetch("text"))
    assert_equal draft.id, payload["id"]
    assert_equal "unconfirmed", payload["accuracy_status"]
  end

  test "save_translation edits a draft and records a version" do
    draft = dictionary_entries(:one) # unconfirmed → editable

    assert_difference -> { draft.versions.count }, +1 do
      post "/mcp",
        params: rpc("tools/call", name: "save_translation",
          arguments: {id: draft.id, translation: "A fresh translation"}),
        headers: json_headers("Bearer #{@token.token}")
      assert_response :success
    end

    result = mcp_result(response)
    refute result["isError"], "expected a successful tool result"
    assert_equal "A fresh translation", draft.reload.translation
    assert_equal @admin.id, draft.translator_id
  end

  test "save_translation refuses to edit a confirmed entry" do
    confirmed = dictionary_entries(:two)

    post "/mcp",
      params: rpc("tools/call", name: "save_translation",
        arguments: {id: confirmed.id, translation: "nope"}),
      headers: json_headers("Bearer #{@token.token}")
    assert_response :success

    result = mcp_result(response)
    assert result["isError"], "expected an error result for a locked confirmed entry"
    refute_equal "nope", confirmed.reload.translation
  end

  test "append_entry_note adds a note to a confirmed entry, keeping earlier notes and changing nothing else" do
    entry = dictionary_entries(:two) # confirmed
    earlier = entry.entry_notes.create!(user: users(:one), body: "An earlier note")

    assert_no_difference -> { entry.versions.count } do
      post "/mcp",
        params: rpc("tools/call", name: "append_entry_note", arguments: {id: entry.id, note: "  Also heard in Acaill  "}),
        headers: json_headers("Bearer #{@token.token}")
    end
    assert_response :success

    result = mcp_result(response)
    refute result["isError"], "expected a successful tool result"
    notes = result.fetch("structuredContent").fetch("entry_notes")
    assert_equal ["An earlier note", "Also heard in Acaill"], notes.pluck("body")
    assert_equal [users(:one).name, @admin.name], notes.pluck("by")
    assert_equal "mcp", notes.last["via"]

    entry.reload
    assert entry.confirmed?
    assert_equal ["Cén chaoi gur éirigh leat", "How did you get on"], [entry.word_or_phrase, entry.translation]
    assert_equal "An earlier note", earlier.reload.body
  end

  test "append_entry_note refuses a blank note" do
    entry = dictionary_entries(:one)

    assert_no_difference -> { EntryNote.count } do
      post "/mcp",
        params: rpc("tools/call", name: "append_entry_note", arguments: {id: entry.id, note: "   "}),
        headers: json_headers("Bearer #{@token.token}")
    end

    assert mcp_result(response)["isError"], "expected an error result for a blank note"
  end

  test "get_dictionary_entry includes the entry's notes" do
    entry = dictionary_entries(:one)
    entry.entry_notes.create!(user: @admin, body: "Check the speaker's other recordings", via: "mcp")

    post "/mcp",
      params: rpc("tools/call", name: "get_dictionary_entry", arguments: {id: entry.id}),
      headers: json_headers("Bearer #{@token.token}")

    payload = JSON.parse(mcp_result(response).fetch("content").first.fetch("text"))
    assert_equal ["Check the speaker's other recordings"], payload.fetch("entry_notes").pluck("body")
  end

  test "rerun_abair_asr returns abair.ie's Irish for a short clip" do
    recording = voice_recordings(:one)
    recording.media.attach(io: file_fixture("test-recording.mp3").open, filename: "test-recording.mp3", content_type: "audio/mpeg")
    Fotheidil::ApiService.any_instance.expects(:recognise)
      .returns({"text" => "tá mé go maith", "captpunct_applied" => false, "request_id" => "req-1"})

    post "/mcp",
      params: rpc("tools/call", name: "rerun_abair_asr", arguments: {recording_id: recording.id, start_seconds: 2, end_seconds: 6}),
      headers: json_headers("Bearer #{@token.token}")

    result = mcp_result(response)
    refute result["isError"], "expected a successful tool result"
    assert_equal "tá mé go maith", result.dig("structuredContent", "text")
    assert_equal [2.0, 6.0], result.fetch("structuredContent").values_at("start_seconds", "end_seconds")
  end

  test "rerun_abair_asr refuses a clip longer than abair.ie takes" do
    Fotheidil::ApiService.any_instance.expects(:recognise).never

    post "/mcp",
      params: rpc("tools/call", name: "rerun_abair_asr", arguments: {recording_id: voice_recordings(:one).id, start_seconds: 0, end_seconds: 45}),
      headers: json_headers("Bearer #{@token.token}")

    result = mcp_result(response)
    assert result["isError"], "expected an error result for a long clip"
    assert_match(/limited to 30 seconds/, result.dig("content", 0, "text"))
  end

  test "calls the get_dictionary_entry tool" do
    entry = dictionary_entries(:two) # confirmed

    post "/mcp",
      params: rpc("tools/call", name: "get_dictionary_entry", arguments: {id: entry.id}),
      headers: json_headers("Bearer #{@token.token}")
    assert_response :success

    content = mcp_result(response).fetch("content").first.fetch("text")
    payload = JSON.parse(content)
    assert_equal entry.id, payload["id"]
    assert_equal entry.translation, payload["translation"]
  end

  test "subscriptions/listen is answered as unimplemented instead of a 500 stream body" do
    version = "2026-07-28"
    meta = {
      "io.modelcontextprotocol/protocolVersion" => version,
      "io.modelcontextprotocol/clientInfo" => {name: "test", version: "1"},
      "io.modelcontextprotocol/clientCapabilities" => {}
    }

    post "/mcp",
      params: rpc("subscriptions/listen", _meta: meta, notifications: {toolsListChanged: true}),
      headers: json_headers("Bearer #{@token.token}")
        .merge("MCP-Protocol-Version" => version, "Mcp-Method" => "subscriptions/listen")

    assert_response :not_found
    assert_equal(-32_601, JSON.parse(response.body).dig("error", "code"))
  end

  test "get_voice_recording returns the supplied full transcripts" do
    recording = voice_recordings(:one)
    recording.update!(transcription: "Bhí sé ag cur báistí.", transcription_en: "It was raining.")

    rec = call_tool("get_voice_recording", id: recording.id).fetch("recording")

    assert_equal "Bhí sé ag cur báistí.", rec["transcription"]
    assert_equal "It was raining.", rec["transcription_en"]
  end

  test "get_voice_recording returns null transcripts when none were supplied" do
    recording = voice_recordings(:one)
    recording.update!(transcription: nil, transcription_en: "")

    rec = call_tool("get_voice_recording", id: recording.id).fetch("recording")

    assert rec.key?("transcription") && rec.key?("transcription_en")
    assert_nil rec["transcription"]
    assert_nil rec["transcription_en"]
  end

  test "recording lists and nested recordings leave the full transcripts out" do
    recording = voice_recordings(:one)
    recording.update!(transcription: "Bhí sé ag cur báistí.", transcription_en: "It was raining.")
    entry = asr_entry(voice_recording: recording)

    nested = call_tool("get_dictionary_entry", id: entry.id).fetch("voice_recording")
    refute nested.key?("transcription")
    refute nested.key?("transcription_en")

    post "/mcp", params: rpc("tools/call", name: "list_voice_recordings", arguments: {}),
      headers: json_headers("Bearer #{@token.token}")
    refute_includes response.body, "Bhí sé ag cur báistí."
  end

  test "save_transcription applies a correction to untouched ASR, marked as the assistant's" do
    entry = asr_entry
    entry.update!(translation: "It was raining hard") # translation-only edits don't count against it
    hypotheses = entry.asr_hypotheses.pluck(:text)

    result = nil
    assert_difference -> { entry.versions.count }, +1 do
      assert_no_difference -> { TranscriptionCandidate.count } do
        result = save_transcription(entry, expected_text: ASR_TEXT, word_or_phrase: "Bhí sé ag cur báistí go trom")
      end
    end

    refute result["isError"], result.dig("content", 0, "text")
    payload = result.fetch("structuredContent")
    assert_equal "applied", payload["outcome"]
    entry.reload
    assert_equal "Bhí sé ag cur báistí go trom", entry.word_or_phrase
    assert_equal "It was raining hard", entry.translation
    assert entry.unconfirmed?
    assert_equal hypotheses, entry.asr_hypotheses.pluck(:text)

    version = PaperTrail::Version.find(payload["version_id"])
    assert_equal @admin.id.to_s, version.whodunnit
    assert_equal "mcp", version.via
    assert_equal ASR_TEXT, version.reify.word_or_phrase
    assert_equal ASR_TEXT, payload["previous_word_or_phrase"]
    assert payload["translation_may_need_review"]
    assert_match(/translation .* may need review/, payload["note"])
    assert_includes payload.dig("entry", "history").pluck("via"), "mcp"
  end

  test "save_transcription applies a correction to a legacy Fotheidil import matched to its unchecked segment" do
    recording = recording_with_segment(checked: false)
    entry = PaperTrail.request(enabled: false) { asr_entry(voice_recording: recording, region_id: "0001", hypothesis: false) }
    entry.update!(translation: "It was raining hard")

    result = save_transcription(entry, expected_text: ASR_TEXT, word_or_phrase: "Bhí sé ag cur báistí go trom")

    assert_equal "applied", result.dig("structuredContent", "outcome"), result.dig("content", 0, "text")
    assert_equal "Bhí sé ag cur báistí go trom", entry.reload.word_or_phrase
    assert_equal ASR_TEXT, recording.reload.segments.first["text"]
  end

  test "save_transcription suggests instead of applying when the text is stale" do
    entry = asr_entry

    assert_suggested(entry, /changed since it was read/) { save_transcription(entry, expected_text: "Bhí sé ag cur", word_or_phrase: SUGGESTION) }
  end

  test "save_transcription suggests for a confirmed entry" do
    entry = asr_entry
    entry.update!(accuracy_status: :confirmed)

    assert_suggested(entry, /is confirmed/) { save_transcription(entry, expected_text: ASR_TEXT, word_or_phrase: SUGGESTION) }
  end

  test "save_transcription suggests for an entry that was confirmed before" do
    entry = asr_entry
    entry.update!(accuracy_status: :confirmed)
    entry.update!(accuracy_status: :unconfirmed)

    assert_suggested(entry, /confirmed before/) { save_transcription(entry, expected_text: ASR_TEXT, word_or_phrase: SUGGESTION) }
  end

  test "save_transcription suggests for a line whose source segment a person checked" do
    entry = asr_entry(voice_recording: recording_with_segment(checked: true), region_id: "0001")

    assert_suggested(entry, /segment was checked/) { save_transcription(entry, expected_text: ASR_TEXT, word_or_phrase: SUGGESTION) }
  end

  test "save_transcription suggests for a line sent to a speaker to check" do
    entry = asr_entry
    SegmentPrompt.create!(dictionary_entry: entry, speaker: users(:one))

    assert_suggested(entry, /sent it to check/) { save_transcription(entry, expected_text: ASR_TEXT, word_or_phrase: SUGGESTION) }
  end

  test "save_transcription suggests for Irish a person has edited, even back to the ASR text" do
    entry = asr_entry
    PaperTrail.request(whodunnit: users(:one).id.to_s) do
      entry.update!(word_or_phrase: "Bhí sé ag cur báistí mhór")
      entry.update!(word_or_phrase: ASR_TEXT)
    end

    assert_suggested(entry, /edited before/) { save_transcription(entry, expected_text: ASR_TEXT, word_or_phrase: SUGGESTION) }
  end

  test "save_transcription suggests for an unconfirmed entry with no ASR evidence" do
    entry = asr_entry(hypothesis: false)

    assert_suggested(entry, /cannot be matched to the raw ASR/) { save_transcription(entry, expected_text: ASR_TEXT, word_or_phrase: SUGGESTION) }
  end

  test "save_transcription suggests for a legacy import whose unchecked segment no longer matches" do
    recording = recording_with_segment(checked: false, text: "Bhí sé ag cur")
    entry = PaperTrail.request(enabled: false) { asr_entry(voice_recording: recording, region_id: "0001", hypothesis: false) }

    assert_suggested(entry, /cannot be matched to the raw ASR/) { save_transcription(entry, expected_text: ASR_TEXT, word_or_phrase: SUGGESTION) }
  end

  test "save_transcription suggests for a legacy import whose history may have been pruned" do
    recording = recording_with_segment(checked: false)
    entry = PaperTrail.request(enabled: false) { asr_entry(voice_recording: recording, region_id: "0001", hypothesis: false) }
    5.times { |i| entry.update!(translation: "Translation #{i}") }

    assert_suggested(entry, /pruned/) { save_transcription(entry, expected_text: ASR_TEXT, word_or_phrase: SUGGESTION) }
  end

  test "save_transcription keeps one open review per recording and replaces a waiting suggestion" do
    first = asr_entry(hypothesis: false)
    second = asr_entry(hypothesis: false, region_start: 3, region_end: 4)

    save_transcription(first, expected_text: ASR_TEXT, word_or_phrase: SUGGESTION)
    save_transcription(second, expected_text: ASR_TEXT, word_or_phrase: SUGGESTION)
    result = save_transcription(first, expected_text: ASR_TEXT, word_or_phrase: "Bhí sé ag cur báistí aréir")

    runs = voice_recordings(:one).transcription_runs.assistant
    assert_equal 1, runs.count
    assert_equal({first.id => "Bhí sé ag cur báistí aréir", second.id => SUGGESTION},
      runs.sole.transcription_candidates.pending.pluck(:dictionary_entry_id, :word_or_phrase).to_h)
    assert_equal "suggested", result.dig("structuredContent", "outcome")
  end

  test "save_transcription refuses a blank replacement" do
    entry = asr_entry

    assert_refused(entry, /cannot be blank/) { save_transcription(entry, expected_text: ASR_TEXT, word_or_phrase: "  ") }
  end

  test "save_transcription skips entries with no recording, even untouched ASR" do
    entry = asr_entry(voice_recording: nil)

    assert_refused(entry, /no recording/) { save_transcription(entry, expected_text: ASR_TEXT, word_or_phrase: SUGGESTION) }
  end

  test "save_transcription refuses a correction that changes nothing" do
    entry = asr_entry(hypothesis: false)

    assert_refused(entry, /same as the current Irish/) { save_transcription(entry, expected_text: ASR_TEXT, word_or_phrase: " #{ASR_TEXT} ") }
  end

  private

  ASR_TEXT = "Bhí sé ag cur báistí"
  SUGGESTION = "Bhí sé ag cur báistí go trom"

  # An entry made the way the import pipeline makes one: machine text, with its raw ASR kept.
  def asr_entry(hypothesis: true, **attrs)
    entry = DictionaryEntry.create!({voice_recording: voice_recordings(:one), owner: users(:one),
                                     speaker: users(:temporary), word_or_phrase: ASR_TEXT, translation: "It was raining",
                                     region_start: 1, region_end: 2}.merge(attrs))
    AsrHypothesis.create!(dictionary_entry: entry, provider: "fotheidil", text: ASR_TEXT) if hypothesis
    entry
  end

  def recording_with_segment(checked:, text: ASR_TEXT)
    recording = voice_recordings(:one)
    recording.update!(diarization_data: {"segments" => [
      {"id" => "0001", "text" => text, "checked" => checked, "speaker" => "SPEAKER_00", "startTimeSeconds" => 1.0, "endTimeSeconds" => 2.0}
    ]})
    recording
  end

  def call_tool(name, **arguments)
    post "/mcp", params: rpc("tools/call", name: name, arguments: arguments),
      headers: json_headers("Bearer #{@token.token}")
    assert_response :success

    JSON.parse(mcp_result(response).fetch("content").first.fetch("text"))
  end

  def save_transcription(entry, expected_text:, word_or_phrase:)
    post "/mcp",
      params: rpc("tools/call", name: "save_transcription",
        arguments: {id: entry.id, expected_text: expected_text, word_or_phrase: word_or_phrase}),
      headers: json_headers("Bearer #{@token.token}")
    assert_response :success

    mcp_result(response)
  end

  # Everything a call could change: the entry, its history, its raw ASR, its recording's segments,
  # and any review queue.
  def corpus_state(entry)
    entry.reload
    [entry.attributes, entry.versions.pluck(:id), entry.asr_hypotheses.pluck(:text),
      entry.voice_recording&.reload&.diarization_data, PaperTrail::Version.count]
  end

  # The call is refused with a matching message and nothing at all changes.
  def assert_refused(entry, message)
    before = corpus_state(entry)

    result = assert_no_difference(-> { TranscriptionRun.count }, -> { TranscriptionCandidate.count }) { yield }

    assert result["isError"], "expected the call to be refused"
    assert_match message, result.dig("content", 0, "text")
    assert_equal before, corpus_state(entry)
  end

  # The correction is not applied (the entry and its history are untouched) but waits, pending, in
  # the recording's assistant review, with the reason it wasn't applied.
  def assert_suggested(entry, reason)
    before = corpus_state(entry)

    result = yield

    refute result["isError"], result.dig("content", 0, "text")
    payload = result.fetch("structuredContent")
    assert_equal "suggested", payload["outcome"]
    assert_match reason, payload["reason"]
    assert_equal before, corpus_state(entry)

    candidate = TranscriptionCandidate.find(payload["suggestion_id"])
    assert candidate.pending? && candidate.differs?
    assert candidate.transcription_run.assistant?
    assert_equal [entry.id, SUGGESTION], [candidate.dictionary_entry_id, candidate.word_or_phrase]
    assert_equal "http://www.example.com/transcription_runs/#{candidate.transcription_run_id}", payload["review_url"]
  end

  def rpc(method, params = {})
    {jsonrpc: "2.0", id: 1, method: method, params: params}.to_json
  end

  def json_headers(authorization = nil)
    headers = {
      "Content-Type" => "application/json",
      "Accept" => "application/json, text/event-stream"
    }
    headers["Authorization"] = authorization if authorization
    headers
  end

  # The Streamable HTTP transport may answer either with a plain JSON body or an SSE stream
  # (a `data:` line per event). Pull the JSON-RPC result out of whichever we received.
  def mcp_result(response)
    body = response.body
    json =
      if response.media_type == "text/event-stream"
        data_line = body.each_line.find { |line| line.start_with?("data:") }
        JSON.parse(data_line.sub("data:", "").strip)
      else
        JSON.parse(body)
      end

    json.fetch("result")
  end
end
