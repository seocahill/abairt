# frozen_string_literal: true

# The min/max peaks the recording player draws from (see AudioPeaks), kept in
# their own row so loading a recording never loads them (#124). Only the peaks
# request reads `data`.
class Waveform < ApplicationRecord
  belongs_to :voice_recording

  validates :samples_per_second, numericality: {only_integer: true, greater_than: 0}
  validates :data, presence: true
  validate :data_is_a_list_of_numbers

  # Changes whenever the peaks are regenerated, so the peaks URL can carry it
  # and be cached for good.
  def self.version_for(voice_recording)
    where(voice_recording: voice_recording).pick(:updated_at)&.to_i
  end

  def version
    updated_at.to_i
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
