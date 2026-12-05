# frozen_string_literal: true

# The min/max peaks the recording player draws from (see AudioPeaks), kept in
# their own row so loading a recording never loads them (#124). Only the peaks
# request reads `data`.
class Waveform < ApplicationRecord
  belongs_to :voice_recording

  validates :voice_recording_id, uniqueness: true
  validates :samples_per_second, numericality: {only_integer: true, greater_than: 0}
  validates :data, presence: true
  validate :data_is_a_list_of_numbers

  # Everything but the peaks themselves, for checks that don't need them.
  scope :without_data, -> { select(:id, :voice_recording_id, :updated_at) }

  # Writes a recording's peaks, replacing any it had. A second job writing the
  # same recording at the same moment updates the row the first one inserted.
  def self.store(voice_recording, peaks)
    attributes = {samples_per_second: peaks["samples_per_second"], data: peaks["data"]}
    find_or_initialize_by(voice_recording: voice_recording).update!(attributes)
  rescue ActiveRecord::RecordNotUnique
    find_by!(voice_recording: voice_recording).update!(attributes)
  end

  # Changes whenever the peaks are regenerated, so the peaks URL can carry it
  # and be cached for good. Microseconds, so two writes in one second differ.
  def self.version_for(voice_recording)
    where(voice_recording: voice_recording).pick(:updated_at)&.to_fs(:usec)
  end

  def version
    updated_at.to_fs(:usec)
  end

  def as_peaks
    {"samples_per_second" => samples_per_second, "data" => data}
  end

  private

  def data_is_a_list_of_numbers
    return if data.blank?

    errors.add(:data, "must be a list of numbers") unless data.is_a?(Array) && data.all?(Numeric)
  end
end
