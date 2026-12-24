# The shape of recording 120 around 146s, with placeholder text: an earlier
# credited line (`kept`, like 32010), the line a person confirmed is spoken
# at 146s (`spoken`, like 32026), a later line repeating the earlier one's
# words over it (`repeat`, like 32143), and two people genuinely speaking at
# once (`first_voice`, `second_voice`). Each line has its own clip and a note.
module RepeatedLines
  def build_repeated_lines(recording = voice_recordings(:two))
    @recording = recording
    @recording.dictionary_entries.each { |entry| entry.update_columns(superseded_by_id: nil) }
    @recording.dictionary_entries.destroy_all
    @recording.update!(duration_seconds: 1326.864)
    @kept = repeated_line("the repeated words", 12.32, 19.34, translator: users(:two))
    @first_voice = repeated_line("the first voice", 30.0, 33.0)
    @second_voice = repeated_line("the second voice", 31.0, 34.0)
    @spoken = repeated_line("the line spoken here", 146.62, 148.85)
    @repeat = repeated_line("The repeated words.", 146.73, 148.78)
    VoiceRecording.reset_counters(@recording.id, :dictionary_entries)
  end

  def repeated_line(text, from, to, **attrs)
    entry = DictionaryEntry.create!({voice_recording: @recording, owner: users(:two), speaker: users(:four),
                                     word_or_phrase: text, translation: "#{text} in English", region_start: from, region_end: to}.merge(attrs))
    entry.media.attach(io: StringIO.new("clip of #{entry.id}"), filename: "#{entry.id}.mp3", content_type: "audio/mpeg")
    entry.entry_notes.create!(user: users(:admin), body: "note on #{text}")
    entry
  end

  # A line as get_dictionary_entry shows it, which is what a proposer passes back.
  def as_read(entry)
    entry.reload.as_json.slice(*Transcription::LineSnapshot::EXPECTED)
  end

  def propose_supersession(entry = @repeat, retained: @kept, by: users(:admin), evidence: "Repeats the earlier line's words where another line is spoken",
    expected: as_read(entry), expected_retained: as_read(retained))
    service = Transcription::ProposeSupersession.new(entry, retained:, by:, expected:, expected_retained:, evidence:)
    [service.call, service]
  end

  def proposed_supersession(...)
    ok, service = propose_supersession(...)
    assert ok, service.error
    service.candidate
  end
end
