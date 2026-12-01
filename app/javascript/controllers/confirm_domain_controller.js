import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["input", "submit"]
  static values = { expected: String }

  connect() {
    this.check()
  }

  check() {
    if (!this.hasInputTarget || !this.hasSubmitTarget) return
    const typed = this.inputTarget.value.trim().toLowerCase()
    const expected = this.expectedValue.trim().toLowerCase()
    const matches = typed === expected || `${typed}.` === expected
    this.submitTarget.disabled = !matches
  }
}
