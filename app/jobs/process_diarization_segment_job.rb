class ProcessDiarizationSegmentJob < ApplicationJob
  queue_as :default

  # Rate limit to avoid pounding abair.ie APIs
  RATE_LIMIT_DELAY = 3.seconds

  def perform(voice_recording_id, segment_data, speaker_id, transcription = nil)
    # Rate limit BEFORE making any API calls (only if we need to transcribe)
    sleep(RATE_LIMIT_DELAY) unless transcription.present?

    voice_recording = VoiceRecording.find(voice_recording_id)

    # Check for existing entry with same fotheidil_id (idempotency)
    if segment_data['fotheidil_id'].present?
      existing_by_id = DictionaryEntry.find_by(
        voice_recording: voice_recording,
        region_id: segment_data['fotheidil_id']
      )

      if existing_by_id
        Rails.logger.info("Skipping segment #{segment_data['fotheidil_id']} - already exists as entry #{existing_by_id.id}")
        return
      end
    end

    # Check for overlapping dictionary entries
    # Don't create if human version already exists in this region
    # Two segments overlap if: NOT (segment1_end <= segment2_start OR segment1_start >= segment2_end)
    # Simplified: they overlap if segment1_start < segment2_end AND segment1_end > segment2_start
    existing_entry = DictionaryEntry
      .where(voice_recording: voice_recording)
      .where(
        "region_start < ? AND region_end > ?",
        segment_data['end'], segment_data['start']
      )
      .where.not(speaker: User.where(role: :temporary))
      .first

    if existing_entry
      Rails.logger.info("Skipping segment #{segment_data['start']}-#{segment_data['end']} - overlaps with human entry #{existing_entry.id}")
      return
    end

    # Find or create temporary speaker user
    name = "#{speaker_id}_#{voice_recording.id}"
    temp_user = User.find_or_create_by(email: "#{name.downcase}@temporary.abairt") do |user|
      user.name = name
      user.role = :temporary
    end

    # A retry after an abair.ie rate limit (#293) carries on with the line it
    # already made, still without its Irish, instead of making a second one.
    # Otherwise create the entry, with the transcription if one was given.
    entry = unfinished_entry(voice_recording, temp_user, segment_data) || DictionaryEntry.create!(
      speaker: temp_user,
      voice_recording: voice_recording,
      owner: voice_recording.owner,
      region_start: segment_data['start'],
      region_end: segment_data['end'],
      region_id: segment_data['fotheidil_id'], # Store Fotheidil segment ID for idempotency
      word_or_phrase: transcription # If provided (e.g., from Fotheidil), skip transcription
    )

    # Keep Fotheidil's raw output; a later human correction replaces word_or_phrase
    AsrHypothesis.record(entry, provider: "fotheidil", text: transcription)

    # Create audio snippet and transcribe if needed
    # (create_audio_snippet skips transcription if word_or_phrase is already present)
    entry.create_audio_snippet

    # Do translation and tagging immediately (Fotheidil provides transcription upfront)
    entry.translate if entry.word_or_phrase.present?
    entry.auto_tag if entry.translation.present?

    # create embedding if translation is present
    entry.create_embedding if entry.translation.present?

    Rails.logger.info("Created and processed dictionary entry #{entry.id} for segment #{segment_data['start']}-#{segment_data['end']}")
  end

  private

  def unfinished_entry(voice_recording, speaker, segment_data)
    DictionaryEntry.find_by(
      voice_recording:, speaker:, word_or_phrase: [nil, ""],
      region_start: segment_data["start"], region_end: segment_data["end"]
    )
  end
end
