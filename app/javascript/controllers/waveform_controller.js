import { Controller } from "@hotwired/stimulus"
import WaveSurfer from "wavesurfer.js"
import RegionsPlugin from "wavesurfer.js/dist/plugin/wavesurfer.regions.js";
import TimelinePlugin from "wavesurfer.js/dist/plugin/wavesurfer.timeline.js";
import FollowAlong from "lib/follow_along";
import PlayerStatus from "lib/player_status";
import { COMPACT_PLAYER_QUERY } from "lib/compact_player";

// Not playable this long after the page (or Try again) asked for it: say so (f314).
const LOAD_TIMEOUT_MS = 20000;
// Peaks only draw the waveform: one that hangs must not hold the audio back (f314).
const PEAKS_TIMEOUT_MS = 8000;

export default class extends Controller {
  static targets = ["waveform", "playButton", "timeDisplay", "transcription", "translation",
                    "gaeSubs", "engSubs", "speed", "video", "editButton", "zoom", "timelineContainer", "startButton", "loopButton", "shortcuts",
                    "captions", "showIrish", "showEnglish", "announcer", "followPill",
                    "status", "statusBody", "statusMessage", "duration"]
  static values = {
    url: String,
    regionsUrl: String,
    peaksUrl: String,
    lazy: Boolean,
    editMode: Boolean,
    entryUpdateUrlTemplate: String,
    startAt: Number,
    startEntryId: Number,
    listening: Boolean,
    earlyPlay: Boolean,
    title: String,
    artist: String,
    follow: Boolean,
    searching: Boolean,
    status: Boolean,
    compact: Boolean
  }

  connect() {
    if (!this.hasWaveformTarget) return;

    // f315: on a phone the time reads h:mm:ss past an hour; wider, as before.
    if (this.compactValue) this.compactQuery = window.matchMedia(COMPACT_PLAYER_QUERY);
    if (this.listeningValue) this.bindListeningControls();
    if (this.hasCaptionsTarget) this.initCaptions();
    if (this.followValue) this.startFollowing();
    if (this.statusValue && !this.lazyValue) this.startStatus();

    if (!this.lazyValue) {
      this.initializeWaveform();
    } else {
      this.showDummyWaveform();
    }
  }

  disconnect() {
    this.unbindListeningControls();
    this.follower?.disconnect();
    this.stopStatus();
    this.waveSurfer?.destroy();
  }

  // ─── Loading, buffering and failure (f314_player_status) ──────────────────

  startStatus() {
    this.status = new PlayerStatus({
      button: this.playButtonTarget,
      body: this.statusBodyTarget,
      message: this.statusMessageTarget
    });
    this._onOnline = () => this.retryWhenOnline();
    this._onOffline = () => { if (!this.playable) this.failLoading(); };
    window.addEventListener('online', this._onOnline);
    window.addEventListener('offline', this._onOffline);
    this.armLoadTimeout();
    if (!navigator.onLine) queueMicrotask(() => this.failLoading());
  }

  stopStatus() {
    if (!this.status) return;
    clearTimeout(this.loadTimer);
    this.mediaWatch?.abort();
    window.removeEventListener('online', this._onOnline);
    window.removeEventListener('offline', this._onOffline);
  }

  armLoadTimeout() {
    clearTimeout(this.loadTimer);
    this.loadTimer = setTimeout(() => { if (!this.playable) this.failLoading(); }, LOAD_TIMEOUT_MS);
  }

  // Buffering while playing, and a media error at any time.
  watchMedia(media) {
    this.mediaWatch?.abort();
    this.mediaWatch = new AbortController();
    const signal = this.mediaWatch.signal;
    media.addEventListener('error', () => this.failLoading(), { signal });
    media.addEventListener('waiting', () => { if (!media.paused && !this.status.failed) this.status.show('buffering'); }, { signal });
    media.addEventListener('playing', () => { if (!this.status.failed) this.status.show('playing'); }, { signal });
  }

  failLoading() {
    clearTimeout(this.loadTimer);
    // On failure only the status row shows, not "Play from" a moment.
    if (this.hasStartButtonTarget) this.startButtonTarget.classList.add('hidden');
    this.playable = false;
    this.pendingLine = null;
    this.shouldAutoPlay = false;
    this.removePlaceholder();
    this.failedOffline = !navigator.onLine;
    this.status.fail({ offline: this.failedOffline });
  }

  // Try again: a fresh player, back where the listener was. The row stays,
  // saying "Trying again…", so keyboard focus stays on Try again until Play works.
  async retry() {
    if (!this.status?.failed) return;
    const position = this.currentTime();
    this.resumeAt = position > 0 ? position : null;
    this.mediaWatch?.abort();
    this.status.retrying();
    this.isReady = false;
    this.playable = false;
    this.waveSurfer?.destroy();
    this.waveSurfer = null;
    this.armLoadTimeout();
    await this.initializeWaveform();
  }

  // Offline when it failed: back online, it tries again once by itself.
  retryWhenOnline() {
    if (!this.status?.failed || !this.failedOffline) return;
    this.failedOffline = false;
    this.retry();
  }

  // The audio can play: Play works, and a failure shown for it goes away.
  markPlayable() {
    this.playable = true;
    this.showDuration();
    if (this.hasPlayButtonTarget) this.playButtonTarget.disabled = false;
    if (!this.status) return;
    clearTimeout(this.loadTimer);
    if (this.status.state === 'loading' || this.status.failed) {
      const hadFocus = this.status.body.contains(document.activeElement);
      this.status.clear();
      this.status.show(this.waveSurfer?.isPlaying() ? 'playing' : 'ready');
      if (hadFocus) this.playButtonTarget.focus();
    }
    if (this.resumeAt != null && this.waveSurfer?.getDuration()) {
      this.seekSeconds(this.resumeAt);
      this.resumeAt = null;
      this.resumed = true; // a moment link must not pull the listener back
    }
  }

  // ─── Listening controls (f81_listening_controls) ──────────────────────────

  bindListeningControls() {
    this._onLineSeek = (event) => this.seekToLine(event.detail.start, event.detail.end);
    this._onKeydown = (event) => this.handleKey(event);
    window.addEventListener('line:seek', this._onLineSeek);
    document.addEventListener('keydown', this._onKeydown);
    this.looping = false;
    this.loopLine = null;
  }

  unbindListeningControls() {
    if (this._onLineSeek) window.removeEventListener('line:seek', this._onLineSeek);
    if (this._onKeydown) document.removeEventListener('keydown', this._onKeydown);
    if (this.listeningValue && 'mediaSession' in navigator) this.clearMediaSession();
  }

  // Lines with a start and end, in playing order.
  lines() {
    return (this._regionsData || [])
      .filter(r => r.region_start != null && r.region_end != null)
      .map(r => ({ start: parseFloat(r.region_start), end: parseFloat(r.region_end) }))
      .sort((a, b) => a.start - b.start);
  }

  async seekToLine(start, end) {
    if (!this.isReady) {
      this.pendingLine = { start, end };
      if (!this.waveSurfer) await this.initializeWaveform();
      return;
    }
    if (this.looping) this.loopLine = { start, end };
    this.seekSeconds(start);
    this.follower?.resume();
    this.waveSurfer.play();
  }

  seekSeconds(seconds) {
    const duration = this.waveSurfer.getDuration();
    if (duration) this.waveSurfer.seekTo(Math.min(Math.max(seconds / duration, 0), 1));
  }

  // Repeats the looped line; called as the player moves.
  loopTick() {
    if (!this.looping || !this.loopLine || !this.waveSurfer.isPlaying()) return;
    if (this.waveSurfer.getCurrentTime() >= this.loopLine.end) this.seekSeconds(this.loopLine.start);
  }

  // If the listener moves the playhead out of the looped line, loop where they went.
  followSeek() {
    if (!this.looping) return;
    const t = this.currentTime();
    if (!this.loopLine || t < this.loopLine.start - 0.05 || t > this.loopLine.end + 0.05) {
      this.loopLine = this.lineAt(t) || this.loopLine;
    }
  }

  lineAt(time) {
    const inside = this.lines().filter(l => time >= l.start && time <= l.end);
    return inside.length ? inside[inside.length - 1] : null;
  }

  // The line under the playhead, or the last one that began before it.
  activeLine() {
    const t = this.currentTime();
    const before = this.lines().filter(l => l.start <= t);
    return this.lineAt(t) || (before.length ? before[before.length - 1] : this.lines()[0] || null);
  }

  replayLine() {
    const line = this.activeLine();
    if (!line) return;
    this.announceLine(line);
    this.seekToLine(line.start, line.end);
  }

  toggleLoop() {
    this.looping = !this.looping;
    // The bar's Loop and, with f315, the one in the More sheet.
    this.loopButtonTargets.forEach(button => button.setAttribute('aria-pressed', String(this.looping)));
    this.loopLine = this.looping ? this.activeLine() : null;
  }

  previousLine() { this.stepLine(-1); }
  nextLine() { this.stepLine(1); }

  stepLine(direction) {
    const lines = this.lines();
    if (!lines.length) return;
    const t = this.currentTime();
    const current = this.activeLine();
    // Match by times: lines() builds new objects on every call.
    let index = current ? lines.findIndex(l => l.start === current.start && l.end === current.end) : -1;
    // A few seconds in, "previous" first returns to the start of this line.
    if (direction < 0 && current && t - current.start > 2) {
      this.announceLine(current);
      return this.seekToLine(current.start, current.end);
    }
    index = Math.min(Math.max(index + direction, 0), lines.length - 1);
    this.announceLine(lines[index]);
    this.seekToLine(lines[index].start, lines[index].end);
  }

  // Tells a screen reader which line it moved to (f260). Only Previous, Next
  // and Replay call this, so continuous playback stays quiet.
  announceLine(line) {
    if (!this.hasAnnouncerTarget) return;
    const lines = this.lines();
    const index = lines.findIndex(l => l.start === line.start && l.end === line.end);
    if (index < 0) return;
    const message = `Line ${index + 1} of ${lines.length}`;
    // Clear first so the same line twice in a row is announced again.
    this.announcerTarget.textContent = '';
    clearTimeout(this._announceTimer);
    this._announceTimer = setTimeout(() => { this.announcerTarget.textContent = message; }, 100);
  }

  skip(seconds) {
    if (!this.waveSurfer || !this.isReady) return;
    this.seekSeconds(this.currentTime() + seconds);
  }

  changeSpeedBy(step) {
    if (!this.hasSpeedTarget) return;
    const options = Array.from(this.speedTarget.options);
    const index = Math.min(Math.max(this.speedTarget.selectedIndex + step, 0), options.length - 1);
    this.speedTarget.selectedIndex = index;
    this.speedTarget.dispatchEvent(new Event('change', { bubbles: true }));
  }

  handleKey(event) {
    if (event.metaKey || event.ctrlKey || event.altKey || event.shiftKey || event.repeat || event.defaultPrevented) return;
    if (this.editModeValue) return;
    const target = event.target;
    if (target.isContentEditable || target.closest?.('input, textarea, select, button, a, summary, [role=button], [role=slider], [role=tab], [role=menuitem], dialog')) return;

    const actions = {
      ' ': () => this.play(),
      ArrowLeft: () => this.previousLine(),
      ArrowRight: () => this.nextLine(),
      r: () => this.replayLine(),
      l: () => this.toggleLoop(),
      ',': () => this.changeSpeedBy(-1),
      '.': () => this.changeSpeedBy(1)
    };
    // Letters in either case; the arrow keys by their own (mixed-case) names.
    const action = actions[event.key] || actions[event.key.toLowerCase()];
    if (!action) return;
    event.preventDefault();
    action();
  }

  toggleShortcuts() {
    if (this.hasShortcutsTarget) this.shortcutsTarget.classList.toggle('hidden');
  }

  // Lock-screen and notification controls, crediting the speaker.
  setupMediaSession() {
    if (!this.listeningValue || !('mediaSession' in navigator)) return;

    if (typeof MediaMetadata !== 'undefined') {
      navigator.mediaSession.metadata = new MediaMetadata({
        title: this.titleValue,
        artist: this.artistValue,
        album: 'Abairt'
      });
    }

    const handlers = {
      play: () => this.waveSurfer.play(),
      pause: () => this.waveSurfer.pause(),
      previoustrack: () => this.previousLine(),
      nexttrack: () => this.nextLine(),
      seekbackward: (details) => this.skip(-(details?.seekOffset || 10)),
      seekforward: (details) => this.skip(details?.seekOffset || 10),
      seekto: (details) => { if (details?.seekTime != null) this.seekSeconds(details.seekTime); }
    };
    Object.entries(handlers).forEach(([name, handler]) => {
      try { navigator.mediaSession.setActionHandler(name, handler); } catch (_) { /* unsupported action */ }
    });
  }

  clearMediaSession() {
    navigator.mediaSession.metadata = null;
    ['play', 'pause', 'previoustrack', 'nexttrack', 'seekbackward', 'seekforward', 'seekto'].forEach(name => {
      try { navigator.mediaSession.setActionHandler(name, null); } catch (_) { /* unsupported action */ }
    });
  }

  // ─── Captions and languages (f260_accessible_player) ──────────────────────

  static CAPTIONS_KEY = 'abairt.captions';

  initCaptions() {
    const choice = this.storedCaptions() || 'ga';
    this.setCaptions(choice);
  }

  // The listener's own choice is remembered; changes made by the Show Irish /
  // Show English boxes last only for this visit.
  changeCaptions(event) {
    this.setCaptions(event.currentTarget.value, { remember: true });
    // Captions in a language the list hides would disagree with it: show it.
    const box = this.languageBox(this.captionsTarget.value);
    if (box && !box.checked) {
      box.checked = true;
      this.applyLanguages();
    }
  }

  setCaptions(choice, { remember = false } = {}) {
    if (!['ga', 'en', 'off'].includes(choice)) choice = 'ga';
    this.captionsTarget.value = choice;
    if (remember) this.storeCaptions(choice);
    if (!this.hasVideoTarget) return;
    // 'disabled' rather than 'hidden', so the browser only fetches the track it shows.
    Array.from(this.videoTarget.textTracks).forEach(track => {
      track.mode = track.language === choice ? 'showing' : 'disabled';
    });
  }

  // Show Irish / Show English: hide a language in the line list. On a video
  // the captions follow: hiding the captioned language moves them to the
  // other shown language (or off), and showing a language turns captions back
  // on only if they were off, never replacing a language already showing.
  toggleLanguage(event) {
    this.applyLanguages();
    if (!this.hasCaptionsTarget) return;

    const box = event.currentTarget;
    const language = box === this.showIrishTarget ? 'ga' : 'en';
    if (box.checked) {
      if (this.captionsTarget.value === 'off') this.setCaptions(language);
    } else if (this.captionsTarget.value === language) {
      const other = language === 'ga' ? 'en' : 'ga';
      this.setCaptions(this.languageBox(other)?.checked ? other : 'off');
    }
  }

  applyLanguages() {
    const layout = document.getElementById('recording-layout');
    if (!layout) return;
    if (this.hasShowIrishTarget) layout.classList.toggle('hide-irish', !this.showIrishTarget.checked);
    if (this.hasShowEnglishTarget) layout.classList.toggle('hide-english', !this.showEnglishTarget.checked);
  }

  languageBox(language) {
    if (language === 'ga') return this.hasShowIrishTarget ? this.showIrishTarget : null;
    if (language === 'en') return this.hasShowEnglishTarget ? this.showEnglishTarget : null;
    return null;
  }

  // localStorage can be blocked (private mode); captions then default to Irish.
  storedCaptions() {
    try { return window.localStorage.getItem(this.constructor.CAPTIONS_KEY); } catch (_) { return null; }
  }

  storeCaptions(choice) {
    try { window.localStorage.setItem(this.constructor.CAPTIONS_KEY, choice); } catch (_) { /* not remembered */ }
  }

  // ─── Dummy waveform (shown while loading) ─────────────────────────────────

  showDummyWaveform() {
    const container = this.waveformTarget;
    if (document.getElementById('waveform-placeholder')) return;

    const width = container.offsetWidth || 800;
    const height = parseInt(container.style.height) || 80;

    container.style.position ||= 'relative';

    const placeholder = document.createElement('div');
    placeholder.id = 'waveform-placeholder';
    placeholder.style.cssText = 'position: absolute; top: 0; left: 0; right: 0; bottom: 0; z-index: 10; pointer-events: none; background: white;';

    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    svg.setAttribute("width", width);
    svg.setAttribute("height", height);
    svg.setAttribute("viewBox", `0 0 ${width} ${height}`);
    svg.style.cssText = "display: block; width: 100%; height: 100%; background: transparent;";

    const barWidth = 2, barGap = 3, totalBarWidth = barWidth + barGap;
    const barCount = Math.floor(width / totalBarWidth);

    for (let i = 0; i < barCount; i++) {
      const barHeight = Math.random() * (height - 20) + 10;
      const rect = document.createElementNS("http://www.w3.org/2000/svg", "rect");
      rect.setAttribute("x", i * totalBarWidth);
      rect.setAttribute("y", (height - barHeight) / 2);
      rect.setAttribute("width", barWidth);
      rect.setAttribute("height", barHeight);
      rect.setAttribute("rx", "3");
      rect.setAttribute("fill", "#E5E7EB");
      svg.appendChild(rect);
    }

    placeholder.appendChild(svg);
    container.appendChild(placeholder);
  }

  removePlaceholder() {
    document.getElementById('waveform-placeholder')?.remove();
  }

  // ─── Playback ─────────────────────────────────────────────────────────────

  async play() {
    if (this.status?.failed) return;
    if (!this.waveSurfer) {
      this.shouldAutoPlay = true;
      await this.initializeWaveform();
    } else {
      this.shouldAutoPlay = false;
      this.waveSurfer.playPause();
    }
  }

  // ─── Initialisation ───────────────────────────────────────────────────────

  async initializeWaveform() {
    // A Try again during a slow start makes the earlier start stale (f314).
    const attempt = this.attempt = (this.attempt || 0) + 1;
    const stale = () => this.status && attempt !== this.attempt;
    if (this.hasPlayButtonTarget) this.playButtonTarget.disabled = true;
    this.status?.show('loading');

    try {
      this.showDummyWaveform();

      const plugins = [
        RegionsPlugin.create({ dragSelection: false, regions: [] })
      ];

      if (this.hasTimelineContainerTarget) {
        plugins.push(
          TimelinePlugin.create({
            container: this.timelineContainerTarget,
            notchPercentHeight: 80,
            labelPadding: 5,
            fontSize: 10,
            primaryColor: '#6B7280',
            secondaryColor: '#9CA3AF',
            primaryFontColor: '#374151',
            secondaryFontColor: '#6B7280'
          })
        );
      }

      this.waveSurfer = WaveSurfer.create({
        container: this.waveformTarget,
        waveColor: this.cssValue('--wave-color', '#6366F1'),
        progressColor: this.cssValue('--wave-progress-color', '#312E81'),
        cursorColor: this.cssValue('--wave-cursor-color', '#F59E0B'),
        barWidth: 2,
        barRadius: 3,
        cursorWidth: 1,
        height: parseInt(this.cssValue('--wave-height', '80'), 10) || 80,
        barGap: 3,
        responsive: true,
        normalize: true,
        backend: 'MediaElement',
        mediaControls: false,
        // Try again (f314) loads the same <video> again, so it must stay on the page.
        ...(this.status ? { removeMediaElementOnDestroy: false } : {}),
        plugins
      });

      this.setupWaveformEventListeners();

      // With stored peaks wavesurfer draws straight away and only reads the
      // media's metadata; without them it downloads and decodes the whole file.
      const peaks = await this.fetchPeaks();
      if (stale()) return;
      const media = this.hasVideoTarget ? this.videoTarget : this.buildAudioElement();
      if (this.status) this.watchMedia(media);
      if (this.earlyPlayValue) this.enablePlayWhenPlayable(media);
      await this.waveSurfer.load(media, peaks, 'metadata');

      // With early play the regions fill in behind playback and never hold the button.
      const regions = this.hasRegionsUrlValue ? this.fetchAndAddRegions() : null;
      if (this.earlyPlayValue) return;
      await regions;
      if (stale()) return;

      // f314: Play waits for audio that can play, not only for the lines.
      if (this.status) return this.enablePlayWhenPlayable(media);
      this.markPlayable();

    } catch (error) {
      this.pendingLine = null;
      this.removePlaceholder();
      console.error('Error initializing waveform:', error);
      if (this.hasPlayButtonTarget) this.playButtonTarget.disabled = true;
      if (this.status && !stale()) this.failLoading();
    }
  }

  // Early play (f125_early_play): the button works as soon as the browser
  // can play the audio, without waiting for the waveform or the regions.
  enablePlayWhenPlayable(media) {
    const enable = () => this.markPlayable();
    if (media.readyState >= 1) return enable();
    media.addEventListener('loadedmetadata', enable, { once: true });
    media.addEventListener('canplay', enable, { once: true });
  }

  // A shared moment link: park the player on that moment and offer a button,
  // since browsers will not start audio on their own.
  applyStartAt() {
    if (!this.hasStartAtValue || !this.hasStartButtonTarget) return;
    if (this.resumed || this.status?.failed) return;

    // Early play: the listener may already be playing; don't yank the playhead.
    if (this.waveSurfer.isPlaying()) return;

    this.startButtonTarget.classList.remove('hidden');

    const duration = this.waveSurfer.getDuration();
    if (duration) this.waveSurfer.seekTo(Math.min(this.startAtValue / duration, 1));

    if (this.hasStartEntryIdValue && this.follower) {
      this.follower.resume();
      this.follower.follow(this.startEntryIdValue);
    } else if (this.hasStartEntryIdValue) {
      const el = document.getElementById(`dictionary_entry_${this.startEntryIdValue}`);
      if (el) this.highlightAndScrollToEntry(el);
    }
  }

  playFromStart() {
    if (this.status?.failed) return;
    this.startButtonTarget.classList.add('hidden');
    const duration = this.waveSurfer?.getDuration();
    if (duration) this.waveSurfer.seekTo(Math.min(this.startAtValue / duration, 1));
    this.waveSurfer?.play();
  }

  currentTime() {
    return this.waveSurfer?.getCurrentTime() || 0;
  }

  buildAudioElement() {
    const audio = document.createElement('audio');
    audio.preload = 'metadata';
    audio.crossOrigin = 'anonymous';
    audio.src = this.urlValue;
    return audio;
  }

  async fetchPeaks() {
    if (!this.hasPeaksUrlValue || !this.peaksUrlValue) return undefined;

    try {
      const signal = this.status ? AbortSignal.timeout(PEAKS_TIMEOUT_MS) : undefined;
      const response = await fetch(this.peaksUrlValue, { headers: { Accept: 'application/json' }, signal });
      if (!response.ok) return undefined;
      const { data } = await response.json();
      return Array.isArray(data) && data.length > 0 ? data : undefined;
    } catch (error) {
      console.warn('Could not load waveform peaks, decoding audio instead:', error);
      return undefined;
    }
  }

  setupWaveformEventListeners() {
    // Stored peaks draw before the media is playable, and phones never report
    // "ready" with metadata-only preload, so the placeholder must not wait for it.
    this.waveSurfer.on('waveform-ready', () => this.removePlaceholder());

    this.waveSurfer.on('ready', () => {
      this.isReady = true;
      this.markPlayable();
      this.setupPitchPreservation();
      setTimeout(() => this.removePlaceholder(), 100);
      this._initZoom();
      this.applyStartAt();
      this.setupMediaSession();
      if (this.pendingLine) {
        const { start, end } = this.pendingLine;
        this.pendingLine = null;
        this.seekToLine(start, end);
      } else if (this.shouldAutoPlay) {
        this.shouldAutoPlay = false;
        if (!this.waveSurfer.isPlaying()) this.waveSurfer.play();
      }
    });

    this.waveSurfer.on('play', () => {
      this.updatePlayButtonState(true);
      this.follower?.start();
    });
    this.waveSurfer.on('pause', () => this.updatePlayButtonState(false));
    this.waveSurfer.on('finish', () => this.updatePlayButtonState(false));

    this.waveSurfer.on('audioprocess', () => {
      if (this.listeningValue) this.loopTick();
      if (!this.waveSurfer.isPlaying()) return;
      const t = this.waveSurfer.getCurrentTime();
      if (this.hasTimeDisplayTarget) this.timeDisplayTarget.textContent = this.formatTime(t);
      this.highlightCurrentEntry(t);
    });

    this.waveSurfer.on('seek', () => {
      if (this.listeningValue) this.followSeek();
      const t = this.waveSurfer.getCurrentTime();
      if (this.hasTimeDisplayTarget) this.timeDisplayTarget.textContent = this.formatTime(t);
      this.highlightCurrentEntry(t);
    });

    if (this.hasTranscriptionTarget && this.hasTranslationTarget) {
      this.waveSurfer.on('region-in', (region) => {
        if (this.hasGaeSubsTarget && this.gaeSubsTarget.checked)
          this.transcriptionTarget.textContent = region.data.transcription;
        if (this.hasEngSubsTarget && this.engSubsTarget.checked)
          this.translationTarget.textContent = region.data.translation;
      });

      this.waveSurfer.on('region-out', () => {
        if (this.hasTranscriptionTarget) this.transcriptionTarget.textContent = "";
        if (this.hasTranslationTarget) this.translationTarget.textContent = "";
      });
    }
  }

  // ─── Regions ──────────────────────────────────────────────────────────────

  async fetchAndAddRegions() {
    try {
      const response = await fetch(this.regionsUrlValue);
      if (!response.ok) throw new Error('Failed to fetch regions');
      this._regionsData = await response.json();
      this._renderRegions();
    } catch (error) {
      console.error('Error fetching regions:', error);
    }
  }

  _renderRegions() {
    if (!this.waveSurfer || !this._regionsData) return;

    this.waveSurfer.clearRegions();
    const editable = this.editModeValue;

    this._regionsData.forEach(region => {
      if (region.region_start == null || region.region_end == null) return;
      this.waveSurfer.addRegion({
        start: parseFloat(region.region_start),
        end: parseFloat(region.region_end),
        drag: editable,
        resize: editable,
        color: editable ? 'rgba(234, 179, 8, 0.25)' : 'rgba(99, 102, 241, 0.12)',
        data: {
          id: region.id,
          transcription: region.word_or_phrase,
          translation: region.translation
        }
      });
    });

    if (editable) this._setupRegionUpdateListener();
  }

  _setupRegionUpdateListener() {
    if (this._regionUpdateHandler) {
      this.waveSurfer.un('region-update-end', this._regionUpdateHandler);
    }

    this._regionUpdateHandler = async (region) => {
      const entryId = region.data?.id;
      if (!entryId || !this.hasEntryUpdateUrlTemplateValue) return;

      const url = this.entryUpdateUrlTemplateValue.replace('ENTRY_ID', entryId);
      const csrfToken = document.querySelector('meta[name="csrf-token"]')?.content;

      try {
        const response = await fetch(url, {
          method: 'PATCH',
          headers: {
            'Content-Type': 'application/json',
            'X-CSRF-Token': csrfToken,
            'Accept': 'application/json'
          },
          body: JSON.stringify({
            dictionary_entry: {
              region_start: region.start.toFixed(3),
              region_end: region.end.toFixed(3)
            }
          })
        });

        if (!response.ok) {
          console.error('Failed to update segment boundary:', await response.text());
        }
      } catch (error) {
        console.error('Error patching segment boundary:', error);
      }
    };

    this.waveSurfer.on('region-update-end', this._regionUpdateHandler);
  }

  // ─── Edit mode ────────────────────────────────────────────────────────────

  toggleEditMode() {
    this.editModeValue = !this.editModeValue;
    this._renderRegions();
    this._updateEditButton();
    this._applyEditModeLayout();
  }

  _updateEditButton() {
    if (!this.hasEditButtonTarget) return;
    const btn = this.editButtonTarget;
    // f260: the button says it is pressed; its pressed colour comes from aria-pressed.
    if (btn.hasAttribute('aria-pressed')) {
      btn.setAttribute('aria-pressed', String(this.editModeValue));
      return;
    }
    if (this.editModeValue) {
      btn.classList.remove('text-gray-400', 'hover:text-gray-600');
      btn.classList.add('text-yellow-500', 'hover:text-yellow-600');
      btn.title = 'Exit segment edit mode';
    } else {
      btn.classList.remove('text-yellow-500', 'hover:text-yellow-600');
      btn.classList.add('text-gray-400', 'hover:text-gray-600');
      btn.title = 'Edit segment boundaries';
    }
  }

  _applyEditModeLayout() {
    const layout    = document.getElementById('recording-layout');
    const leftPanel = document.getElementById('recording-left-panel');
    const infoboxes = document.getElementById('recording-infoboxes');
    const rightPanel = document.getElementById('recording-right-panel');

    if (!layout) return; // not on the show page

    if (this.editModeValue) {
      // Stack waveform above entries, spanning full width
      layout.style.flexDirection = 'column';

      if (leftPanel) {
        leftPanel.style.width      = '100%';
        leftPanel.style.maxHeight  = 'none';
        leftPanel.style.overflow   = 'visible';
        leftPanel.style.flexShrink = '0';
        leftPanel.style.borderRight = 'none';
      }

      if (infoboxes) infoboxes.style.display = 'none';

      if (rightPanel) {
        rightPanel.style.width = '100%';
      }
    } else {
      // Restore two-column layout
      layout.style.flexDirection = '';

      if (leftPanel) {
        leftPanel.style.cssText = '';
      }

      if (infoboxes) infoboxes.style.display = '';

      if (rightPanel) {
        rightPanel.style.width = '';
      }
    }

    // Give the browser one frame to reflow, then redraw at new width.
    // When entering edit mode snap zoom to 50% of slider range for useful granularity.
    requestAnimationFrame(() => {
      if (!this.isReady || !this.waveSurfer) return;
      if (this.editModeValue) {
        const mid = Math.round((parseFloat(this.zoomTarget?.min || 1) + parseFloat(this.zoomTarget?.max || 500)) / 2);
        if (this.hasZoomTarget) this.zoomTarget.value = mid;
        this.waveSurfer.zoom(mid);
      } else {
        this.waveSurfer.zoom(this._currentZoom());
      }
    });
  }

  // ─── Zoom ─────────────────────────────────────────────────────────────────

  _currentZoom() {
    return this.hasZoomTarget ? parseFloat(this.zoomTarget.value) : 1;
  }

  _initZoom() {
    if (!this.waveSurfer || !this.isReady) return;
    const duration = this.waveSurfer.getDuration();
    if (!duration) return;

    const containerWidth = this.waveformTarget.offsetWidth || 800;
    const fitZoom = Math.max(1, Math.floor(containerWidth / duration));

    if (this.hasZoomTarget) this.zoomTarget.value = fitZoom;
    this.waveSurfer.zoom(fitZoom);
  }

  zoom(event) {
    event.preventDefault();
    if (!this.waveSurfer || !this.isReady) return;
    this.waveSurfer.zoom(parseFloat(event.currentTarget.value));
  }

  resetZoom() {
    this._initZoom();
  }

  // ─── Playback speed ───────────────────────────────────────────────────────

  changeSpeed(event) {
    event.preventDefault();
    if (!this.waveSurfer) return;
    const speed = parseFloat(event.currentTarget.value);
    const media = this.waveSurfer.backend?.media;
    if (media) {
      media.playbackRate = speed;
    } else {
      this.waveSurfer.setPlaybackRate(speed);
    }
  }

  // ─── Pitch preservation ───────────────────────────────────────────────────

  setupPitchPreservation() {
    const media = this.waveSurfer.backend?.media;
    if (!media) return;
    media.preservesPitch = true;
    media.mozPreservesPitch = true;
    media.webkitPreservesPitch = true;
  }

  // ─── Highlight current entry ──────────────────────────────────────────────

  // A value from a CSS custom property set around the player (the redesign's
  // player bar sets its colours and height), or the original when none is set.
  cssValue(name, fallback) {
    const value = getComputedStyle(this.element).getPropertyValue(name).trim()
    return value || fallback
  }

  highlightCurrentEntry(currentTime) {
    if (this.follower) return this.follower.follow(this.regionAt(currentTime)?.data?.id);

    document.querySelectorAll('.waveform-active-entry').forEach(el => {
      el.classList.remove('waveform-active-entry', 'bg-blue-50', 'border-blue-500', 'border-2', 'shadow-lg', 'scale-[1.02]');
    });

    const currentRegion = this.regionAt(currentTime);
    if (currentRegion?.data?.id) {
      this.findAndHighlightEntry(currentRegion.data.id);
    }
  }

  // When multiple regions overlap at the time, prefer the most specific
  // (latest-starting) one — it's the innermost/narrowest match.
  regionAt(time) {
    const regions = this.waveSurfer.regions?.list;
    if (!regions) return null;

    const matchingRegions = Object.values(regions).filter(r => time >= r.start && time <= r.end);
    return matchingRegions.length > 0
      ? matchingRegions.reduce((best, r) => r.start > best.start ? r : best)
      : null;
  }

  // ─── Following the playing line (f313_follow_along) ───────────────────────

  startFollowing() {
    this.follower = new FollowAlong({
      player: this.element,
      pill: this.hasFollowPillTarget ? this.followPillTarget : null,
      load: (entryId) => this.loadEntryIfNeeded(entryId),
      searching: this.searchingValue
    });
    this.follower.connect();
  }

  // "Back to the current line".
  resumeFollow() {
    this.follower?.resumeFromPill();
  }

  async findAndHighlightEntry(entryId) {
    let el = document.getElementById(`dictionary_entry_${entryId}`);

    if (!el) {
      const success = await this.loadEntryIfNeeded(entryId);
      if (success) el = document.getElementById(`dictionary_entry_${entryId}`);
    }

    if (el) this.highlightAndScrollToEntry(el);
  }

  async loadEntryIfNeeded(entryId) {
    const infiniteScrollEl = document.querySelector('[data-controller*="infinite-scroll"]');
    if (!infiniteScrollEl) return false;

    const ctrl = this.application.getControllerForElementAndIdentifier(infiniteScrollEl, 'infinite-scroll');
    if (!ctrl) return false;

    for (let i = 0; i < 10; i++) {
      if (!document.querySelector("a[rel='next']")) return false;
      await ctrl.loadMore();
      await new Promise(r => setTimeout(r, 300));
      if (document.getElementById(`dictionary_entry_${entryId}`)) return true;
    }
    return false;
  }

  highlightAndScrollToEntry(el) {
    el.classList.add('waveform-active-entry', 'bg-blue-50', 'border-blue-500', 'border-2', 'shadow-lg', 'scale-[1.02]');
    el.scrollIntoView({ behavior: 'smooth', block: 'start' });
  }

  // ─── UI helpers ───────────────────────────────────────────────────────────

  updatePlayButtonState(isPlaying) {
    if (!this.hasPlayButtonTarget) return;
    if (this.status) {
      if (!this.status.failed) this.status.show(isPlaying ? 'playing' : 'ready');
      return;
    }
    const btn = this.playButtonTarget;
    const svg = btn.querySelector('svg');
    const span = btn.querySelector('span');

    if (isPlaying) {
      if (svg) svg.innerHTML = '<path fill-rule="evenodd" d="M18 10a8 8 0 11-16 0 8 8 0 0116 0zM7 8a1 1 0 012 0v4a1 1 0 11-2 0V8zm5-1a1 1 0 00-1 1v4a1 1 0 102 0V8a1 1 0 00-1-1z" clip-rule="evenodd" />';
      if (span) span.textContent = 'Pause';
      btn.setAttribute('aria-label', 'Pause');
    } else {
      if (svg) svg.innerHTML = '<path fill-rule="evenodd" d="M10 18a8 8 0 100-16 8 8 0 000 16zM9.555 7.168A1 1 0 008 8v4a1 1 0 001.555.832l3-2a1 1 0 000-1.664l-3-2z" clip-rule="evenodd" />';
      if (span) span.textContent = 'Play';
      btn.setAttribute('aria-label', 'Play');
    }
  }

  formatTime(seconds, { hours = this.compactQuery?.matches } = {}) {
    const s = Math.floor(seconds);
    if (hours && s >= 3600) {
      const m = Math.floor(s / 60) % 60;
      return `${Math.floor(s / 3600)}:${String(m).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`;
    }
    return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
  }

  // The recording's length beside the time (f315, phones only).
  showDuration() {
    const duration = this.waveSurfer?.getDuration();
    if (this.hasDurationTarget && duration) this.durationTarget.textContent = `/ ${this.formatTime(duration, { hours: true })}`;
  }
}
