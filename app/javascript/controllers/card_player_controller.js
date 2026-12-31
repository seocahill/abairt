import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["button", "playIcon", "pauseIcon", "loadingIcon", "progress", "time"]
  // status (flag f314): a spinner until the audio really plays, and
  // "Couldn't play" when it can't; the button is named after the recording.
  static values = { url: String, status: Boolean, title: String }

  connect() {
    this.playing = false
    if (this.hasTimeTarget) this.timeText = this.timeTarget.textContent
  }

  disconnect() {
    if (this.audio) {
      this.audio.pause()
      this.audio = null
    }
  }

  toggle() {
    if (!this.audio) {
      this.audio = new Audio(this.urlValue)
      this.audio.preload = "none"
      this.audio.addEventListener("timeupdate", () => this.updateProgress())
      this.audio.addEventListener("ended", () => this.stop())
      if (this.statusValue) this.watch(this.audio)
    }

    if (this.playing) {
      this.audio.pause()
      this.showPlay()
    } else {
      // Pause any other playing cards
      document.querySelectorAll("[data-controller='card-player']").forEach(el => {
        if (el !== this.element) {
          const ctrl = this.application.getControllerForElementAndIdentifier(el, "card-player")
          if (ctrl?.playing) ctrl.stop()
        }
      })
      if (this.statusValue) return this.start()
      this.audio.play()
      this.showPause()
    }
  }

  // ─── Loading and failure (f314_player_status) ───────────────────────────

  // The Pause icon waits for the audio to actually play.
  start() {
    if (this.failed && this.hasTimeTarget) this.timeTarget.textContent = this.timeText
    this.failed = false
    this.showLoading()
    const audio = this.audio
    audio.play().catch((error) => {
      // Paused before it started: not a failure.
      if (error.name !== "AbortError" && audio === this.audio) this.fail()
    })
  }

  watch(audio) {
    audio.addEventListener("playing", () => { if (audio === this.audio) this.showPause() })
    audio.addEventListener("waiting", () => { if (audio === this.audio && !audio.paused) this.showLoading() })
    audio.addEventListener("error", () => { if (audio === this.audio) this.fail() })
  }

  // Back to Play; the next tap starts over with a fresh request.
  fail() {
    this.audio.pause()
    this.audio = null
    this.failed = true
    this.showPlay()
    if (this.hasProgressTarget) this.progressTarget.style.width = "0%"
    if (this.hasTimeTarget) this.timeTarget.textContent = "Couldn't play"
  }

  showLoading() {
    this.playing = true
    this.showIcon("loading")
    this.nameButton("Loading")
    if (this.hasButtonTarget) this.buttonTarget.setAttribute("aria-busy", "true")
  }

  showIcon(name) {
    if (this.hasPlayIconTarget) this.playIconTarget.classList.toggle("hidden", name !== "play")
    if (this.hasPauseIconTarget) this.pauseIconTarget.classList.toggle("hidden", name !== "pause")
    if (this.hasLoadingIconTarget) this.loadingIconTarget.classList.toggle("hidden", name !== "loading")
  }

  stop() {
    if (this.audio) this.audio.pause()
    this.showPlay()
    if (this.hasProgressTarget) this.progressTarget.style.width = "0%"
  }

  updateProgress() {
    if (!this.audio || !this.audio.duration) return
    const pct = (this.audio.currentTime / this.audio.duration) * 100
    if (this.hasProgressTarget) this.progressTarget.style.width = `${pct}%`
    if (this.hasTimeTarget) this.timeTarget.textContent = this.formatTime(this.audio.currentTime)
  }

  showPlay() {
    this.playing = false
    this.showIcon("play")
    this.nameButton("Play")
    if (this.hasButtonTarget) this.buttonTarget.removeAttribute("aria-busy")
  }

  showPause() {
    this.playing = true
    this.showIcon("pause")
    this.nameButton("Pause")
    if (this.hasButtonTarget) this.buttonTarget.removeAttribute("aria-busy")
  }

  // The button's name follows its state, when it has one (flag f258, #258),
  // with the recording's title when it has that too (f314).
  nameButton(name) {
    if (this.hasButtonTarget && this.buttonTarget.hasAttribute("aria-label")) {
      this.buttonTarget.setAttribute("aria-label", this.statusValue && this.titleValue ? `${name} ${this.titleValue}` : name)
    }
  }

  formatTime(s) {
    const m = Math.floor(s / 60)
    return `${m}:${String(Math.floor(s % 60)).padStart(2, "0")}`
  }
}
