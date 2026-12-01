import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["tab", "panel"]
  static values = { active: { type: String, default: "records" } }

  connect() {
    this.show(this.activeValue)
  }

  select(event) {
    event.preventDefault()
    this.show(event.currentTarget.dataset.tabName)
  }

  show(name) {
    this.tabTargets.forEach((tab) => {
      const isActive = tab.dataset.tabName === name
      tab.classList.toggle("border-indigo-600", isActive)
      tab.classList.toggle("text-indigo-600", isActive)
      tab.classList.toggle("border-transparent", !isActive)
      tab.classList.toggle("text-slate-500", !isActive)
    })

    this.panelTargets.forEach((panel) => {
      panel.classList.toggle("hidden", panel.dataset.tabName !== name)
    })
  }
}
