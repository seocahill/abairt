namespace :peaks do
  desc "Queue waveform peak generation for recordings without a waveform (only fills the waveforms table)"
  task backfill: :environment do
    VoiceRecording.where.missing(:waveform).find_each do |recording|
      GeneratePeaksJob.perform_later(recording.id)
    end
  end
end
