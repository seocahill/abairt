require "test_helper"
require Rails.root.join("db/migrate/20261206090000_create_waveforms")

class CreateWaveformsTest < ActiveSupport::TestCase
  setup do
    @migration = CreateWaveforms.new
    @migration.verbose = false
    # The table already exists in the test schema; take it away to run the
    # copy against.
    @migration.migrate(:down)
    @recording = voice_recordings(:one)
    @other = voice_recordings(:two)
  end

  test "peaks already on a recording are copied into its waveform" do
    set_old_peaks(@recording, {"samples_per_second" => 8, "data" => [-0.5, 0.5, -0.25, 0.25]})

    @migration.migrate(:up)

    waveform = Waveform.find_by!(voice_recording: @recording)
    assert_equal 8, waveform.samples_per_second
    assert_equal [-0.5, 0.5, -0.25, 0.25], waveform.data
    assert_predicate waveform, :valid?
  end

  test "the old column is left exactly as it was" do
    json = {"samples_per_second" => 8, "data" => [-0.5, 0.5]}.to_json
    set_old_peaks(@recording, json)

    @migration.migrate(:up)

    assert_equal json, old_peaks(@recording)
  end

  test "recordings without usable peaks get no waveform" do
    set_old_peaks(@recording, nil)
    set_old_peaks(@other, [1, 2, 3])

    @migration.migrate(:up)

    assert_equal 0, Waveform.count
  end

  test "empty or malformed peaks are skipped" do
    set_old_peaks(@recording, {"samples_per_second" => 8, "data" => []})
    set_old_peaks(@other, {"data" => [0.1, 0.2]})

    @migration.migrate(:up)

    assert_equal 0, Waveform.count
  end

  private

  def set_old_peaks(recording, value)
    value = value.to_json unless value.nil? || value.is_a?(String)
    VoiceRecording.where(id: recording.id).update_all(["peaks = ?", value])
  end

  def old_peaks(recording)
    ActiveRecord::Base.connection.select_value(
      ActiveRecord::Base.sanitize_sql(["SELECT peaks FROM voice_recordings WHERE id = ?", recording.id])
    )
  end
end
