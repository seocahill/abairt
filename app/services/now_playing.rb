# frozen_string_literal: true

# A recording and one of its lines for the home page's "now playing" card
# (flag redesign): a different story on each visit, opened at that line.
# Prefers a recording with a named speaker, so the card doesn't introduce a
# voice as SPEAKER_00_22, and a line a native speaker has checked, so the
# first Irish a newcomer reads is right.
#
#   NowPlaying.pick              # => #<data NowPlaying::Pick recording=…, line=…>
#   NowPlaying.pick&.seconds     # => 30.4
class NowPlaying
  Pick = Data.define(:recording, :line) do
    def seconds = line.region_start.to_f
  end

  def self.pick(recordings = VoiceRecording.listenable)
    recording = random(recordings.spoken_by(User.where.not(role: :temporary))) || random(recordings)
    return unless recording

    line = line_for(recording)
    Pick.new(recording:, line:) if line
  end

  def self.random(recordings) = recordings.reorder(Arel.sql("RANDOM()")).first

  def self.line_for(recording)
    lines = recording.dictionary_entries.active
      .where.not(region_start: nil)
      .where.not(word_or_phrase: [nil, ""])
      .where.not(translation: [nil, ""])
      .reorder(:region_start)
    lines.confirmed_accuracy.first || lines.first
  end
end
