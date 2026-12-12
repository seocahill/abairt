class HomeController < ApplicationController
  skip_after_action :verify_authorized

  def index
    @pins = User.where(role: [:speaker, :teacher]).pins
    @stats = {
      recordings: VoiceRecording.count,
      speakers: User.speaker.count,
      phrases: DictionaryEntry.where.not(speaker_id: nil).count,
      with_audio: DictionaryEntry.has_recording.count
    }
    @android_version = AndroidRelease.latest if android_version_enabled?
    load_redesign if redesign?
  end

  private

  # The redesigned home page (flag redesign): a story already cued up, and the
  # newest recordings to listen to.
  def load_redesign
    @now_playing = NowPlaying.pick
    @recent = VoiceRecording.listenable.includes(:speakers).order(created_at: :desc).limit(4)
  end

  def android_version_enabled?
    Flipper.enabled?(:f126_android_version, current_user)
  end
end
