import { Controller } from "@hotwired/stimulus"

// The report toolbar. Choosing a named range reruns the report with it; editing
// a date by hand makes the range a custom one. The server works out the dates.
export default class extends Controller {
  static targets = ["preset", "date"]

  presetChosen() {
    if (this.presetTarget.value) this.element.requestSubmit()
  }

  dateEdited() {
    this.presetTarget.value = ""
  }
}
