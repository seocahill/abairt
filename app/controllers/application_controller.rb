# frozen_string_literal: true

class ApplicationController < ActionController::Base
  include Pagy::Method
  include Authentication
  include SetCurrentRequestDetails
  include Pundit::Authorization

  unless Rails.env.production?
    include ActiveStorage::SetCurrent
  end

  PAGE_SIZE = 15

  helper_method :current_user, :admin_user?, :admin_page?, :search_to_moment?, :a11y_basics?, :line_editing?, :accessible_player?, :player_status?, :compact_player?, :redesign?, :redesign_available?
  before_action :set_paper_trail_whodunnit
  after_action :verify_authorized, except: [:index, :show], unless: :rails_engine_controller?

  rescue_from Pundit::NotAuthorizedError, with: :user_not_authorized

  def user_not_authorized
    redirect_back(fallback_location: root_path, alert: "Caithfidh tú a bheith sínithe isteach!")
  end

  def current_user
    User.where(confirmed: true).find_by(id: session[:user_id])
  end

  def admin_user?
    user = User.find_by(id: session[:user_id])
    user&.admin?
  end

  def admin_page?
    controller_path.start_with?("admin/") || controller_path == "admin_emails"
  end

  def root_redirect
    authorize User
    if current_user
      redirect_to user_path(current_user)
    else
      redirect_to home_path
    end
  end

  def ensure_admin
    user = User.find_by(id: session[:user_id])
    unless user&.admin?
      redirect_to root_path, alert: 'Ní féidir leat an leathanach sin a rochtain.'
    end
  end

  # Search results open recordings at the matching line (flag f170).
  def search_to_moment?
    return @search_to_moment if defined?(@search_to_moment)
    @search_to_moment = Flipper.enabled?(:f170_search_to_moment, current_user)
  end

  # Search also finds mutated Irish spellings and half-typed words (flag f171).
  def mutation_search?
    return @mutation_search if defined?(@mutation_search)
    @mutation_search = Flipper.enabled?(:f171_mutation_search, current_user)
  end

  # Simpler sign-up and a password link on your own profile (flag f121).
  def simple_signup?
    return @simple_signup if defined?(@simple_signup)
    @simple_signup = Flipper.enabled?(:f121_simple_signup, current_user)
  end

  # Page language, titles, skip link, named controls and the accessible phone
  # menu (flag f258).
  def a11y_basics?
    return @a11y_basics if defined?(@a11y_basics)
    @a11y_basics = Flipper.enabled?(:f258_a11y_basics, current_user)
  end

  # Edit a line with a keyboard or on a phone, on recordings and the
  # dictionary (flag f259).
  def line_editing?
    return @line_editing if defined?(@line_editing)
    @line_editing = Flipper.enabled?(:f259_line_editing, current_user)
  end

  # Recording player: named, easy-to-hit controls, captions on videos and the
  # current line announced (flag f260).
  def accessible_player?
    return @accessible_player if defined?(@accessible_player)
    @accessible_player = Flipper.enabled?(:f260_accessible_player, current_user)
  end

  # The players say when audio is loading, buffering or can't be played, with
  # Try again on the recording page (flag f314).
  def player_status?
    return @player_status if defined?(@player_status)
    @player_status = Flipper.enabled?(:f314_player_status, current_user)
  end

  # On phones the docked recording player is one slim row, with the rest in a
  # More sheet (flag f315).
  def compact_player?
    return @compact_player if defined?(@compact_player)
    @compact_player = Flipper.enabled?(:f315_compact_player, current_user)
  end

  # The 2026 redesign (flag redesign, on by default): the new look for every
  # listener and contributor page, unless this browser chose Old Abairt
  # (ClassicLooksController). Admin pages have the new look for every admin
  # without a flag.
  def redesign?
    return @redesign if defined?(@redesign)
    @redesign = redesign_available? && cookies[ClassicLooksController::COOKIE].blank?
  end

  # Whether there is a new look to switch to: false when the flag is off.
  def redesign_available?
    Flipper.enabled?(:redesign, current_user)
  end

  private

  # Cuts a line's clip (and transcribes it if it has no Irish) during the
  # request. A request can't wait out an abair.ie rate limit the way a job
  # retries it (#293), so the line is kept without its Irish, as before.
  def cut_audio_snippet(entry)
    entry.create_audio_snippet
  rescue Asr::AbairClient::RateLimited => e
    Rails.logger.warn("No transcription for DictionaryEntry##{entry.id}: #{e.message}")
  end

  # Shows why a save failed inside the line's open edit form (flag f259).
  def edit_errors_stream(entry)
    turbo_stream.update_all("##{helpers.dom_id(entry)} [data-inline-edit-target='errors']",
      partial: "dictionary_entries/edit_errors", locals: {entry:})
  end

  def rails_engine_controller?
    # Skip Pundit verification for Rails engine controllers
    # Mission Control and other engines have their own authorization
    self.class.name.start_with?("MissionControl::")
  end
end
