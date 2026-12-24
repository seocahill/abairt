module VoiceRecordingsHelper
  # The versioned peaks URL the player fetches, or nil before peaks exist.
  # Only the waveform's timestamp is read here, never its data (#124).
  def waveform_peaks_path(recording)
    version = Waveform.version_for(recording)
    peaks_voice_recording_path(recording, v: version) if version
  end

  def speakers_identified_label(recording)
    total = recording.users.size
    identified = recording.users.reject(&:temporary?).size
    "#{identified}/#{total} speakers identified"
  end

  def transcriptions_confirmed_label(recording)
    total = recording.dictionary_entries.active.count
    confirmed = recording.dictionary_entries.active.confirmed_accuracy.count
    "#{confirmed}/#{total} transcriptions confirmed"
  end

  # How much of a recording native speakers have checked, for the redesign's
  # transcript card (flag redesign).
  #   checked_lines(recording) # => {checked: 12, total: 133, percent: 9}
  def checked_lines(recording)
    total = recording.dictionary_entries.active.count
    checked = recording.dictionary_entries.active.confirmed_accuracy.count
    {checked:, total:, percent: total.zero? ? 0 : (checked * 100.0 / total).round}
  end

  def pill_color(entry)
    case entry.quality
    when "low"
      "bg-gray-100 text-gray-800 text-xs font-medium me-2 px-2.5 py-0.5 rounded-full dark:bg-gray-700 dark:text-gray-300"
    when "fair"
      "bg-indigo-100 text-indigo-800 text-xs font-medium me-2 px-2.5 py-0.5 rounded-sm dark:bg-gray-700 dark:text-indigo-400 border border-indigo-400"
    when "good"
      "bg-yellow-100 text-yellow-800 text-xs font-medium me-2 px-2.5 py-0.5 rounded-sm dark:bg-gray-700 dark:text-yellow-300 border border-yellow-300"
    when "excellent"
      "bg-green-100 text-green-800 text-xs font-medium me-2 px-2.5 py-0.5 rounded-sm dark:bg-gray-700 dark:text-green-400 border border-green-400"
    end
  end
end
