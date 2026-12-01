import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = {
    url: String,
    interval: { type: Number, default: 5000 }
  }

  connect() {
    this.handleVisibilityChange = this.handleVisibilityChange.bind(this)
    document.addEventListener("visibilitychange", this.handleVisibilityChange)
    this.startTimer()
  }

  disconnect() {
    document.removeEventListener("visibilitychange", this.handleVisibilityChange)
    this.stopTimer()
  }

  startTimer() {
    this.stopTimer()
    this.timer = setInterval(() => {
      if (!document.hidden) {
        this.refresh()
      }
    }, this.intervalValue)
  }

  stopTimer() {
    if (this.timer) {
      clearInterval(this.timer)
      this.timer = null
    }
  }

  refresh() {
    if (this.element.src) {
      this.element.reload()
    } else if (this.hasUrlValue) {
      this.element.src = this.urlValue
    }
  }

  handleVisibilityChange() {
    if (document.hidden) {
      this.stopTimer()
    } else {
      this.refresh()
      this.startTimer()
    }
  }
}
