# frozen_string_literal: true

require "pdf-reader"
require "stringio"

# Turns a PDF's positioned text runs into simple table rows. Bank statements
# are laid out as rows of cells, and PDF::Reader exposes each text run with an
# x/y position, so grouping by y and sorting by x recovers the table without any
# AI. Used by the per-bank statement formats.
module Pdf::TextTable
  Cell = Data.define(:x, :text)
  Row = Data.define(:y, :cells)

  def self.rows(content, password: nil)
    reader = if password.present?
      PDF::Reader.new(StringIO.new(content.to_s), password: password)
    else
      PDF::Reader.new(StringIO.new(content.to_s))
    end

    reader.pages.flat_map { |page| page_rows(page) }
  end

  def self.page_rows(page)
    grouped = page.runs.group_by { |run| (run.y * 2).round / 2.0 }

    grouped.sort_by { |y, _runs| -y }.map do |y, runs|
      cells = merge_cells(runs.sort_by(&:x))
      Row.new(y: y, cells: cells)
    end.reject { |row| row.cells.empty? }
  end

  # Runs inside one visual cell are occasionally split by the PDF writer.
  # Merge runs that sit within a couple of points of each other so "Withdraw"
  # and "n" do not become separate columns.
  def self.merge_cells(runs)
    cells = []
    runs.each do |run|
      text = run.text.to_s.strip
      next if text.empty?

      previous = cells.last
      if previous && run.x <= previous[:right] + 2
        previous[:text] = "#{previous[:text]} #{text}".strip
        previous[:right] = [ previous[:right], run.x + run.width ].max
      else
        cells << { x: run.x, text: text, right: run.x + run.width }
      end
    end
    cells.map { |cell| Cell.new(x: cell[:x], text: cell[:text]) }
  end
end
