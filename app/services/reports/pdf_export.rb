require "prawn"
require "prawn/table"

module Reports
  # A report table as a PDF: the header block, then the table as the page shows
  # it. Drawn with Prawn like the invoice, so it needs nothing outside Ruby.
  class PdfExport
    include ActionView::Helpers::NumberHelper

    FONT_DIR = InvoicePdf::FONT_DIR
    INK, DIM, RULE = InvoicePdf::INK, InvoicePdf::DIM, InvoicePdf::RULE
    PORTRAIT_COLUMNS = 6   # more than this and the page turns on its side

    def initialize(table, organization_name:, decimals: true)
      @table, @organization_name, @decimals = table, organization_name, decimals
    end

    def filename = @table.filename("pdf")
    def layout   = @table.columns.size > PORTRAIT_COLUMNS ? :landscape : :portrait

    # The table as text: the heading row, then every row.
    def rows
      [ @table.columns.map(&:label) ] +
        @table.rows.map { |row| row.cells.each_with_index.map { |cell, i| write(cell, @table.columns[i]) } }
    end

    def render
      table, text = @table, rows
      size = table.columns.size > 10 ? 7 : 9
      Prawn::Document.new(page_size: "LETTER", page_layout: layout, margin: 42,
                          info: { Title: [ table.title, table.subtitle ].compact.join(", "), Author: @organization_name, Creator: @organization_name }) do |pdf|
        pdf.font_families.update("Body" => { normal: FONT_DIR.join("LiberationSans-Regular.ttf").to_s, bold: FONT_DIR.join("LiberationSans-Bold.ttf").to_s })
        pdf.font "Body"
        pdf.fill_color INK
        pdf.text table.title, size: 16, style: :bold
        pdf.fill_color DIM
        pdf.text @organization_name, size: 10
        pdf.text table.subtitle.to_s, size: 10
        pdf.fill_color INK
        pdf.move_down 14

        figures = table.columns.each_index.reject { |i| table.columns[i].type == :text }
        pdf.table(text, width: pdf.bounds.width, header: true,
                  cell_style: { borders: [ :bottom ], border_color: RULE, border_width: 0.5, padding: [ 5, 4 ], size: size }) do |t|
          t.row(0).font_style = :bold
          t.row(0).text_color = DIM
          t.row(0).border_color = INK
          t.row(0).border_width = 1
          figures.each { |i| t.column(i).align = :right }
          table.rows.each_with_index do |row, i|
            next if row.kind.in?(%i[row note])
            t.row(i + 1).font_style = :bold
            t.row(i + 1).borders = row.kind == :section ? [] : [ :top ]
            t.row(i + 1).border_color = INK
            t.row(i + 1).border_width = row.kind == :total ? 1 : 0.5
          end
        end
        pdf.number_pages "#{table.title} · #{@organization_name} · page <page> of <total>", at: [ 0, -18 ], width: pdf.bounds.width, align: :center, size: 7.5, color: DIM
      end.render
    end

    private

    def write(cell, column)
      case cell
      when nil  then ""
      when Date then cell.strftime("%b %-d, %Y")
      when Numeric
        column.type == :percent ? "#{number_with_precision(cell, precision: 1)}%" : number_to_currency(cell, precision: @decimals ? 2 : 0)
      else cell.to_s
      end
    end
  end
end
