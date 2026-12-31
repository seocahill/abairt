// The recording player says what its audio is doing (flag f314_player_status).
//
// One state for the Play button at a time:
//   loading   → spinner, "Loading…", disabled, aria-busy  (until the audio is playable;
//               after Try again the row says "Trying again…")
//   ready     → play icon, "Play"
//   playing   → pause icon, "Pause"
//   buffering → spinner, "Buffering…", aria-busy  (still a button: clicking pauses)
//   failed    → play icon, "Play", disabled, and the status row below the
//               controls says why, with Try again
//
// The waveform controller decides when the state changes; this only shows it.
// Nothing about a failure is sent anywhere (#74).

const PLAY = '<path fill-rule="evenodd" d="M10 18a8 8 0 100-16 8 8 0 000 16zM9.555 7.168A1 1 0 008 8v4a1 1 0 001.555.832l3-2a1 1 0 000-1.664l-3-2z" clip-rule="evenodd" />'
const PAUSE = '<path fill-rule="evenodd" d="M18 10a8 8 0 11-16 0 8 8 0 0116 0zM7 8a1 1 0 012 0v4a1 1 0 11-2 0V8zm5-1a1 1 0 00-1 1v4a1 1 0 102 0V8a1 1 0 00-1-1z" clip-rule="evenodd" />'

const BUTTON = {
  loading: { icon: "spinner", text: "Loading…", disabled: true },
  ready: { icon: PLAY, text: "Play" },
  playing: { icon: PAUSE, text: "Pause" },
  // Named with what a press does, beside what it shows.
  buffering: { icon: "spinner", text: "Buffering…", label: "Buffering… Pause" },
  failed: { icon: PLAY, text: "Play", disabled: true }
}

export const MESSAGES = {
  failed: "Couldn't load the audio. Check your connection and try again.",
  offline: "You're offline. It will try again when you're back online.",
  retrying: "Trying again…"
}

export default class PlayerStatus {
  // button: the Play button, holding the play icon, the spinner and a label.
  // body: the status row, hidden until a failure; message: its text.
  constructor({ button, body, message }) {
    this.button = button
    this.body = body
    this.message = message
    this.state = "loading"
  }

  show(state) {
    this.state = state
    const { icon, text, label: name = text, disabled = false } = BUTTON[state]
    const spinning = icon === "spinner"
    const playIcon = this.button.querySelector('[data-player-icon="play"]')
    const spinner = this.button.querySelector('[data-player-icon="spinner"]')

    playIcon?.classList.toggle("hidden", spinning)
    spinner?.classList.toggle("hidden", !spinning)
    if (playIcon && !spinning) playIcon.innerHTML = icon
    const label = this.button.querySelector("span")
    if (label) {
      label.textContent = text
      // On a phone the spinner alone says it, so Play keeps its width and the
      // controls beside it don't jump; wider screens fit every label.
      label.classList.toggle("max-sm:sr-only", spinning)
    }
    this.button.setAttribute("aria-label", name)
    this.button.disabled = disabled
    if (spinning) {
      this.button.setAttribute("aria-busy", "true")
    } else {
      this.button.removeAttribute("aria-busy")
    }
  }

  fail({ offline = false } = {}) {
    this.show("failed")
    this.message.textContent = offline ? MESSAGES.offline : MESSAGES.failed
    this.body.hidden = false
  }

  // Try again pressed: the row stays (and keeps focus) until the audio plays or fails again.
  retrying() {
    this.show("loading")
    this.message.textContent = MESSAGES.retrying
    this.body.hidden = false
  }

  clear() {
    this.body.hidden = true
    this.message.textContent = ""
  }

  get failed() {
    return this.state === "failed"
  }
}
