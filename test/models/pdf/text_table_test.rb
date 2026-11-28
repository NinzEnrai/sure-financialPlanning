require "test_helper"

class Pdf::TextTableTest < ActiveSupport::TestCase
  test "recovers positioned rows from a real statement PDF" do
    content = file_fixture("imports/sample_bank_statement.pdf").binread

    rows = Pdf::TextTable.rows(content)

    assert rows.any?
    assert rows.any? { |row| row.cells.any? { |cell| cell.text.match?(/Paid in/i) } }
    assert rows.any? { |row| row.cells.any? { |cell| cell.text.match?(/TFH385MBXJ/) } }
  end
end
