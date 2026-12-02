import { Controller } from "@hotwired/stimulus"

// The report toolbar. Choosing a named range reruns the report with it; editing
// a date by hand makes the range a custom one. The server works out the dates,
// and when the report comes back the date fields take the ones it ran for.
export default class extends Controller {
  static targets = ["preset", "from", "to"]

  presetChosen() {
    if (this.presetTarget.value) this.element.requestSubmit()
  }

  dateEdited() {
    this.presetTarget.value = ""
  }

  // The report's frame has redrawn (the toolbar sits outside it).
  ranFor(event) {
    const head = event.target.querySelector?.(".report-head")
    if (!head) return
    this.element.querySelectorAll("details[open]").forEach(panel => panel.open = false)
    if (this.hasFromTarget && head.dataset.from) this.fromTarget.value = head.dataset.from
    if (this.hasToTarget && head.dataset.to) this.toTarget.value = head.dataset.to
  }
}
