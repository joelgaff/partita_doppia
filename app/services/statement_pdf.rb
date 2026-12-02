require "prawn"
require "prawn/table"

# A customer statement as a PDF, in the invoice's hand: who it is from and
# for, each line with a running balance, and what is owed.
class StatementPdf
  include ActionView::Helpers::NumberHelper

  FONT_DIR = InvoicePdf::FONT_DIR
  INK, DIM, RULE = InvoicePdf::INK, InvoicePdf::DIM, InvoicePdf::RULE

  def initialize(statement)
    @statement = statement
    @org       = statement.organization
  end

  def filename = @statement.filename

  # The table as text: a heading row, the opening balance when there is one, then each line.
  def rows
    money = ->(amount) { number_to_currency(amount) }
    [ [ "Date", "Transaction", "Reference", "Amount", "Balance" ] ] +
      (@statement.opening ? [ [ "", "Opening balance", "", "", money.(@statement.opening) ] ] : []) +
      @statement.lines.map { |l| [ l.date.strftime("%b %-d, %Y"), l.label, l.reference.to_s, money.(l.amount), money.(l.balance) ] }
  end

  def render
    statement, text = @statement, rows
    Prawn::Document.new(page_size: "LETTER", margin: 54, info: { Title: statement.title, Author: @org.name, Creator: @org.name }) do |pdf|
      pdf.font_families.update("Body" => { normal: FONT_DIR.join("LiberationSans-Regular.ttf").to_s, bold: FONT_DIR.join("LiberationSans-Bold.ttf").to_s })
      pdf.font "Body"
      pdf.fill_color INK
      pdf.text "STATEMENT", size: 26, style: :bold, character_spacing: 1.5
      pdf.fill_color DIM
      pdf.text statement.activity? ? statement.period.label : "As at #{statement.to.strftime('%b %-d, %Y')}", size: 11
      pdf.fill_color INK
      pdf.move_down 18
      pdf.text "From", size: 8, color: DIM
      pdf.text @org.name, size: 12, style: :bold
      @org.settings.mailing_address_lines.each { |line| pdf.text line, size: 10 }
      pdf.move_down 10
      pdf.text "To", size: 8, color: DIM
      pdf.text statement.contact.name, size: 12, style: :bold
      pdf.move_down 18
      pdf.table(text, header: true, width: pdf.bounds.width, cell_style: { size: 9, borders: [ :bottom ], border_color: RULE, padding: [ 6, 4 ] }) do |t|
        t.row(0).font_style = :bold
        t.columns(3..4).align = :right
      end
      pdf.move_down 14
      pdf.text "Balance owing: #{number_to_currency(statement.balance)}", size: 13, style: :bold, align: :right
    end.render
  end
end
