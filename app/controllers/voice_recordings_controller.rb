class VoiceRecordingsController < ApplicationController
  before_action :set_voice_recording, only: %i[show edit update destroy add_region import_status retranscribe autocorrect]
  skip_after_action :verify_authorized, only: [:tags]
  PAGE_SIZE = 15 # Define the constant at the top of the controller
  LINES_PER_RECORDING = 3
  # Ties fall back to id so infinite scroll's pages never overlap.
  LIST_ORDERS = {
    "newest" => {created_at: :desc, id: :desc},
    "oldest" => {created_at: :asc, id: :asc},
    "best" => {dictionary_entries_count: :desc, id: :desc}
  }.freeze

  def index
    @new_voice_recording = VoiceRecording.new
    @view_mode = params[:view] == "list" ? "list" : "map" # Default to map view

    if params[:preview].present?
      @recording = VoiceRecording.find(params[:preview])
    end

    @pagy, @recordings = pagy(listed_recordings.preload(:tags).with_attached_media, limit: PAGE_SIZE)
    preload_card_speakers(@recordings)
    @line_matches = matching_lines(@recordings) if search_to_moment? && params[:search].present?
    # @regions = set_regions if @voice_recording
    @pins = place_pages? ? PlacePins.new.call : recording_pins

    respond_to do |format|
      format.html { @tags = TagCounts.new(VoiceRecording).call.first(15) }
      format.turbo_stream do
        render turbo_stream: [
          turbo_stream.append(
            "recordings-container",
            partial: "recording",
            collection: @recordings
          ),
          turbo_stream.replace(
            "pagination",
            partial: "shared/pagination",
            locals: {pagy: @pagy, infinite_scroll: true}
          )
        ]
      end
    end
  end

  def tags
    all_tags = TagCounts.new(VoiceRecording).call

    # Apply letter filter (A-Z)
    if params[:letter].present? && params[:letter].match?(/^[A-Za-z]$/)
      letter = params[:letter].downcase
      all_tags = all_tags.select { |tag| tag.name.downcase.start_with?(letter) }
    end

    # Apply search filter
    if params[:search].present?
      search_term = params[:search].downcase
      all_tags = all_tags.select { |tag| tag.name.downcase.include?(search_term) }
    end

    # Sort by count (default) or name
    all_tags = if params[:order] == "name"
      all_tags.sort_by(&:name)
    else
      all_tags.sort_by { |tag| [-tag.taggings_count, tag.name] }
    end

    # Paginate the array
    @pagy, @tags = pagy(:offset, all_tags, limit: 50)
  end

  def show
    # Turbo follows a form's redirect here asking for a stream too; only the
    # infinite scroll's next-page requests (which carry a page) want one.
    request.format = :html if request.format.turbo_stream? && params[:page].blank?

    @recording = VoiceRecording.includes(voice_recording_locations: :location).find(params[:id])
    @regions = set_regions
    if current_user
      @last_speaker_name = @recording.dictionary_entries.last&.speaker&.name
      @new_dictionary_entry = @recording.dictionary_entries.build
      @speaker_names = User.where(role: [:speaker, :teacher]).pluck(:name)
    end

    @moment_links = moment_links?
    @listening_controls = listening_controls?
    @early_play = early_play?
    @check_mode = Flipper.enabled?(:f140_check_mode, current_user)
    @retranscribe = retranscribe?
    @moment = moment_link if (@moment_links || search_to_moment?) && params[:q].blank? && params[:page].blank? && request.format.html?

    # Improve pagination query to be more efficient
    lines = @recording.dictionary_entries
    lines = lines.search(params[:q], forms: mutation_search?) if search_to_moment? && params[:q].present?
    @pagy, @entries = pagy(
      lines
        .includes(:speaker, :versions, media_attachment: :blob)
        .where.not(id: nil)
        .reorder(:region_start),
      limit: PAGE_SIZE,
      page: moment_page
    )

    set_transcription_review if @retranscribe

    respond_to do |format|
      format.html
      format.turbo_stream do
        render turbo_stream: [
          turbo_stream.append("entries-container",
            partial: "voice_recordings/dictionary_entries/entry",
            collection: @entries,
            locals: {moment_links: @moment_links, listening_controls: @listening_controls, recording: @recording, stale_translation_ids: @stale_translation_ids}),
          turbo_stream.replace("pagination",
            partial: "shared/pagination",
            locals: {pagy: @pagy})
        ]
      end
    end
  end

  def import_status
    authorize @voice_recording
    render json: {
      status: @voice_recording.import_status,
      media_attached: @voice_recording.media.attached?
    }
  end

  # GET /voice_recordings/new
  def new
    @voice_recording = VoiceRecording.new(owner: current_user)
    authorize @voice_recording
  end

  # GET /voice_recordings/1/edit
  def edit
    authorize @voice_recording
  end

  # POST /voice_recordings or /voice_recordings.json
  def create
    @voice_recording = VoiceRecording.new(voice_recording_params.except(:trim_start, :trim_end, :should_trim, :use_fotheidil_api).merge(user_id: current_user.id))
    authorize @voice_recording

    respond_to do |format|
      if @voice_recording.save
        # Process with Fotheidil operation (handles upload or existing video_id)
        ProcessFotheidilVideoJob.perform_later(@voice_recording.id, voice_recording_params[:fotheidil_video_id])

        format.html { redirect_to voice_recording_url(@voice_recording), notice: "Voice recording was successfully created." }
        format.json { render :show, status: :created, location: @voice_recording }
      else
        format.html { render :new, status: :unprocessable_entity }
        format.json { render json: @voice_recording.errors, status: :unprocessable_entity }
      end
    end
  end

  # PATCH/PUT /voice_recordings/1 or /voice_recordings/1.json
  def update
    authorize @voice_recording

    respond_to do |format|
      if @voice_recording.update(voice_recording_params)
        format.html { redirect_to voice_recording_url(@voice_recording), notice: "Voice recording was successfully updated." }
        format.json { render :show, status: :ok, location: @voice_recording }
      else
        format.html { render :edit, status: :unprocessable_entity }
        format.json { render json: @voice_recording.errors, status: :unprocessable_entity }
      end
    end
  end

  # DELETE /voice_recordings/1 or /voice_recordings/1.json
  def destroy
    authorize @voice_recording
    @voice_recording.destroy

    respond_to do |format|
      format.html { redirect_to voice_recordings_url, notice: "Voice recording was successfully destroyed." }
      format.json { head :no_content }
    end
  end

  def retranscribe
    authorize @voice_recording

    duplicate = @voice_recording.dup
    duplicate.assign_attributes(
      description: "Retranscription of #{@voice_recording.title} (original: /voice_recordings/#{@voice_recording.id})",
      diarization_status: nil,
      import_status: nil,
      diarization_data: nil,
      dictionary_entries_count: 0
    )
    duplicate.media.attach(@voice_recording.media.blob)

    if duplicate.save
      ProcessFotheidilVideoJob.perform_later(duplicate.id, @voice_recording.fotheidil_video_id)
      redirect_to voice_recording_url(duplicate), notice: "Retranscription started. This may take several minutes."
    else
      redirect_to voice_recording_url(@voice_recording), alert: "Failed to create retranscription: #{duplicate.errors.full_messages.join(", ")}"
    end
  end

  def autocorrect
    authorize @voice_recording

    unless @voice_recording.transcription.present?
      return redirect_to voice_recording_url(@voice_recording), alert: "No transcript found. Add a transcript to the recording first."
    end

    AutocorrectTranscriptionsJob.perform_later(@voice_recording.id)
    redirect_to voice_recording_url(@voice_recording), notice: "Autocorrect started. Entries will be updated shortly."
  end

  def add_region
    entry = @voice_recording.dictionary_entries.new(voice_recording_params.merge(user_id: current_user.id))

    authorize(entry)

    # add a small amount of time to the region start to avoid overlap
    entry.region_start += 0.01
    respond_to do |format|
      if entry.save
        entry.create_audio_snippet
        format.html { redirect_to voice_recording_url(@voice_recording), notice: "New segment added." }
      else
        format.html { redirect_to voice_recording_url(@voice_recording), alert: "Failed to add new segment #{entry.errors.full_messages.join(", ")}." }
      end
    end
  end

  def subtitles
    @recording = VoiceRecording.find(params[:id])
    authorize @recording, :show?
    @entries = @recording.dictionary_entries.order(:region_start)
    @lang = params[:lang] || "ga"

    Rails.logger.debug { "Generating subtitles for recording #{@recording.id} in language #{@lang}" }
    Rails.logger.debug { "Found #{@entries.count} entries" }
    Rails.logger.debug { "First entry: #{@entries.first.attributes}" } if @entries.any?

    response.headers["Content-Type"] = "text/vtt; charset=utf-8"
    response.headers["Content-Disposition"] = "inline; filename=#{@recording.title}_#{@lang}.vtt"
    response.headers["Access-Control-Allow-Origin"] = "*"

    render layout: false
  end

  def regions
    @recording = VoiceRecording.find(params[:id])
    authorize @recording, :show?

    regions = @recording.dictionary_entries.where.not(region_start: nil).order(:region_start).map { |e|
      e.slice(:region_id, :region_start, :region_end, :word_or_phrase, :translation, :id)
    }

    Rails.logger.debug { "Sending regions: #{regions.inspect}" }
    render json: regions
  end

  def peaks
    @recording = VoiceRecording.find(params[:id])
    authorize @recording, :show?

    waveform = Waveform.without_data.find_by(voice_recording: @recording)
    return head :not_found unless waveform

    # A public response must not carry anyone's session cookie.
    request.session_options[:skip] = true
    # The page asks for a versioned URL, which never changes content, so it
    # can be kept for good; any other request revalidates against the ETag.
    if params[:v].to_s == waveform.version
      expires_in 1.year, public: true, immutable: true
    else
      expires_now
    end
    render json: Waveform.find(waveform.id).as_peaks if stale?(waveform, public: true)
  end

  private

  # Re-transcribing without losing anyone's work (#133).
  def retranscribe?
    Flipper.enabled?(:f133_retranscribe, current_user)
  end

  # The latest re-transcription for the status strip, the assistant's
  # suggestions waiting for an admin, and which of the shown lines have new
  # Irish beside an older translation.
  def set_transcription_review
    @transcription_run = @recording.transcription_runs.fotheidil.newest_first.first
    @assistant_run = @recording.transcription_runs.assistant.awaiting_review.newest_first.first if current_user&.admin?
    @can_retranscribe = @recording.media.attached? && TranscriptionRunPolicy.new(current_user, @transcription_run || TranscriptionRun.new(voice_recording: @recording)).create?
    @stale_translation_ids = TranscriptionCandidate.stale_translation_entry_ids(@entries.to_a)
  end

  def listening_controls?
    Flipper.enabled?(:f81_listening_controls, current_user)
  end

  def early_play?
    Flipper.enabled?(:f125_early_play, current_user)
  end

  def place_pages?
    Flipper.enabled?(:f172_place_pages, current_user)
  end

  # The list's recordings for the search, tag, voice and dialect in the URL,
  # in the chosen order. Filters are id subqueries (see VoiceRecording), so
  # there is no DISTINCT and pagy's count is the number you can scroll through.
  def listed_recordings
    records = VoiceRecording.all
    if params[:search].present?
      records = records.matching(params[:search], speakers: listed_speakers, lines: spoken_lines)
    elsif params[:voice].present? || params[:dialect].present?
      records = records.spoken_by(listed_speakers)
    end
    records = records.with_tag(params[:tag]) if params[:tag].present?
    records.order(LIST_ORDERS.fetch(params[:order], LIST_ORDERS["newest"]))
  end

  # Voice and dialect apply to one speaker together, as they always have: a
  # recording is listed when one of its speakers has both. An unknown value
  # becomes IS NULL, and neither column is ever NULL, so it lists nothing.
  def listed_speakers
    speakers = User.all
    speakers = speakers.where(voice: User.voices[params[:voice]]) if params[:voice].present?
    speakers = speakers.where(dialect: User.dialects[params[:dialect]]) if params[:dialect].present?
    speakers
  end

  # The cards name the speakers the filter matched, as they always have: with
  # a dialect or voice, only those speakers; a recording found only by a
  # speaker's name, only the speakers with that name. Filtered cards list them
  # by id, as the old joined query did for dialect and search (its order for a
  # voice filter followed no rule); unfiltered, in order of speech.
  def preload_card_speakers(recordings)
    speakers = listed_speakers
    speakers = speakers.order(:id) if params[:search].present? || params[:voice].present? || params[:dialect].present?
    if params[:search].present?
      titled = VoiceRecording.where(id: recordings.map(&:id)).titled(params[:search], lines: spoken_lines).ids
      named, recordings = recordings.partition { |recording| titled.exclude?(recording.id) }
      preload_speakers(named, speakers.named_like(params[:search]))
    end
    preload_speakers(recordings, speakers)
  end

  def preload_speakers(recordings, speakers)
    ActiveRecord::Associations::Preloader.new(records: recordings, associations: :speakers, scope: speakers).call
  end

  # Lines that say the search, as a subquery, when search reaches the lines.
  def spoken_lines
    return unless search_to_moment?

    DictionaryEntry.search(params[:search], forms: mutation_search?).reorder(nil).select(:voice_recording_id)
  end

  # One pin per recording: the place's coordinates first, then the speakers'.
  # With f172_place_pages on, PlacePins groups them into one pin per place.
  def recording_pins
    location_pins = VoiceRecording
      .joins(:location)
      .where.not(locations: {latitude: nil, longitude: nil})
      .pluck("voice_recordings.id", "voice_recordings.title", "locations.name", "locations.latitude", "locations.longitude")
      .map { |id, title, name, lat, lng| {recording_id: id, recording_title: title, location_name: name, lat: lat.to_f, lng: lng.to_f} }

    speaker_pins = VoiceRecording
      .joins(:users)
      .where.not(users: {lat_lang: [nil, ""]})
      .where.not(id: location_pins.pluck(:recording_id))
      .distinct
      .pluck("voice_recordings.id", "voice_recordings.title", "users.name", "users.lat_lang")
      .map { |id, title, speaker, lat_lang|
        lat, lng = lat_lang.split(",").map(&:to_f)
        {recording_id: id, recording_title: title, location_name: speaker, lat: lat, lng: lng}
      }

    location_pins + speaker_pins
  end

  def moment_links?
    Flipper.enabled?(:f82_moment_links, current_user)
  end

  # The first few lines that match the search, per recording on this page.
  def matching_lines(recordings)
    DictionaryEntry.search(params[:search], forms: mutation_search?)
      .where(voice_recording_id: recordings.map(&:id))
      .where.not(region_start: nil)
      .limit(200)
      .group_by(&:voice_recording_id)
      .transform_values { |lines| lines.sort_by(&:region_start).first(LINES_PER_RECORDING) }
  end

  # The moment a shared link points at, if the flag is on and `t` makes sense.
  def moment_link
    seconds = MomentLink.parse(params[:t])
    MomentLink.new(@recording, seconds) if seconds
  end

  # Open on the page of lines holding the shared moment; later pages are
  # fetched by infinite scroll with an explicit page, which wins.
  def moment_page
    @moment&.page(PAGE_SIZE)
  end

  # Use callbacks to share common setup or constraints between actions.
  def set_voice_recording
    @voice_recording = VoiceRecording.find(params[:id])
  end

  def set_regions
    @recording.dictionary_entries.map { |e|
      e.slice(:region_id, :region_start, :region_end, :word_or_phrase, :translation, :id)
    }
  end

  # Only allow a list of trusted parameters through.
  def voice_recording_params
    params.require(:voice_recording).permit(:title, :description, :transcription, :transcription_en, :media, :tag_list, :region_id, :region_start, :region_end, :use_fotheidil_api, :fotheidil_video_id, user_ids: [])
  end
end
