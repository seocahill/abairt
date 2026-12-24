# frozen_string_literal: true

# How big the collection is, for the home and about pages.
#
#   CollectionStats.current  # => {recordings: 1204, speakers: 310, phrases: 52_000, with_audio: 707}
class CollectionStats
  def self.current
    {
      recordings: VoiceRecording.count,
      speakers: User.speaker.count,
      phrases: DictionaryEntry.active.where.not(speaker_id: nil).count,
      with_audio: DictionaryEntry.active.has_recording.count
    }
  end
end
