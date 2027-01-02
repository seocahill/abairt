# frozen_string_literal: true

module ApplicationHelper
  # Stimulus controllers are lazily loaded (#210), so a page fetches a
  # controller only once it sees it in the DOM. The Stimulus bootstrap and the
  # controllers on the listening path get a modulepreload on every page, so
  # the player never waits on a chain of round trips.
  LISTENING_CONTROLLERS = %w[waveform audio_player card_player infinite_scroll line_seek drawer collapse].freeze
  # Modules those controllers import, so they don't wait on a second round trip.
  LISTENING_MODULES = %w[lib/follow_along lib/compact_player].freeze

  def listening_controller_preload_tags
    modules = %w[controllers/index controllers/application] + LISTENING_CONTROLLERS.map { "controllers/#{it}_controller" } + LISTENING_MODULES
    javascript_module_preload_tag(*modules.map { asset_path("#{it}.js") })
  end

  def current_user_can_edit
    current_user
  end

  def flash_class(type)
    if type == "alert"
      "red"
    else
      "green"
    end
  end

  def user_gravatar(user)
    return 'http://secure.gravatar.com/avatar/' unless user

    gravatar_id = Digest::MD5.hexdigest(user.email.downcase)
    gravatar_url = "http://secure.gravatar.com/avatar/#{gravatar_id}"
    image_tag(gravatar_url, alt: user.name)
  end

  def page_title
    content_for(:page_title)
  end

  def format_duration(seconds)
    return "0:00" if seconds.nil?
    total_seconds = seconds.round
    minutes = total_seconds / 60
    remaining_seconds = total_seconds % 60
    "#{minutes}:#{format('%02d', remaining_seconds)}"
  end
end
