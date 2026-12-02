import { Controller } from "@hotwired/stimulus"

// The Budget Manager's grid. Keeps every total in step with what is typed,
// fills a row to the right from the cell last worked in (the same figure, or
// growing by a percent a month), and on a phone shows one month at a time.
export default class extends Controller {
  static targets = ["row", "rowTotal", "percent", "sectionTotal", "sectionRowTotal", "net", "netTotal", "monthPicker"]

  connect() {
    this.money = new Intl.NumberFormat("en-US", { style: "currency", currency: "USD" })
    this.showMonth()
    this.recalc()
  }

  // The cell a row tool starts from.
  remember(event) {
    event.target.closest("tr").dataset.anchor = event.target.dataset.m
  }

  fillRight(event) {
    this.along(event, (first) => first)
  }

  grow(event) {
    const row = event.target.closest("tr")
    const percent = this.read(row.querySelector("[data-budget-grid-target='percent']").value)
    if (percent === null) return
    this.along(event, (first, steps) => first * Math.pow(1 + percent / 100, steps))
  }

  recalc() {
    const months = {}, sections = {}
    this.rowTargets.forEach((row) => {
      const sign = Number(row.dataset.sign), section = row.dataset.section
      let total = 0
      this.cells(row).forEach((input) => {
        const amount = this.read(input.value) || 0, m = input.dataset.m
        total += amount
        months[m] = (months[m] || 0) + sign * amount
        sections[section] ||= {}
        sections[section][m] = (sections[section][m] || 0) + amount
      })
      row.querySelector("[data-budget-grid-target='rowTotal']").textContent = this.money.format(total)
    })
    this.sectionTotalTargets.forEach((cell) => {
      cell.textContent = this.money.format((sections[cell.dataset.section] || {})[cell.dataset.m] || 0)
    })
    this.sectionRowTotalTargets.forEach((cell) => {
      cell.textContent = this.money.format(this.sum(Object.values(sections[cell.dataset.section] || {})))
    })
    this.netTargets.forEach((cell) => { cell.textContent = this.money.format(months[cell.dataset.m] || 0) })
    if (this.hasNetTotalTarget) this.netTotalTarget.textContent = this.money.format(this.sum(Object.values(months)))
  }

  // On a phone only the chosen month's column shows (see the stylesheet).
  showMonth() {
    if (!this.hasMonthPickerTarget) return
    const chosen = this.monthPickerTarget.value
    this.element.querySelectorAll("th[data-m], td[data-m]").forEach((cell) => {
      cell.classList.toggle("shown", cell.dataset.m === chosen)
    })
  }

  // Private

  // Writes figure(first, steps) into each cell to the right of the row's anchor:
  // the cell last focused, or the first with a figure in it.
  along(event, figure) {
    event.preventDefault()
    const row = event.target.closest("tr"), cells = this.cells(row)
    let from = cells.findIndex((input) => input.dataset.m === row.dataset.anchor)
    if (from < 0 || this.read(cells[from].value) === null) from = cells.findIndex((input) => this.read(input.value) !== null)
    if (from < 0) return
    const first = this.read(cells[from].value)
    cells.slice(from + 1).forEach((input, i) => { input.value = figure(first, i + 1).toFixed(2) })
    this.recalc()
  }

  cells(row) {
    return Array.from(row.querySelectorAll("input[name^='cells']"))
  }

  // "1,300.50" and "$40" are numbers; a blank or anything else is null.
  read(text) {
    const plain = String(text).replace(/[$,\s]/g, "")
    if (plain === "" || isNaN(Number(plain))) return null
    return Number(plain)
  }

  sum(numbers) {
    return numbers.reduce((total, n) => total + n, 0)
  }
}
