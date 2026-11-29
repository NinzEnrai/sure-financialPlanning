# frozen_string_literal: true

module BankStatement
  # Reads the table rows recovered by Pdf::TextTable using a bank format's column
  # names and date formats. Returns rows ready for PdfImport#extracted_data.
  class TableParser
    Transaction = Struct.new(:date, :name, :amount, :reference, :balance, keyword_init: true)

    def initialize(rows, format:)
      @rows = rows
      @format = format
    end

    def transactions
      header_index = rows.index { |row| header?(row) }
      return [] unless header_index

      columns = columns_for(rows[header_index])
      return [] if columns[:date].nil? || columns[:description].nil?

      parsed = []
      rows[(header_index + 1)..].to_a.each do |row|
        date = parse_date(cell_for(row, columns[:date]))
        if date
          parsed << build_transaction(row, columns, date)
        elsif parsed.any? && !header?(row) && continuation?(row)
          parsed.last.name = [ parsed.last.name, cell_for(row, columns[:description]) ].compact.join(" ").strip
        end
      end
      parsed.reject { |transaction| transaction.amount.zero? }
    end

    private
      attr_reader :rows, :format

      def header?(row)
        labels = row.cells.map(&:text)
        date = format.column_aliases[:date]
        description = format.column_aliases[:description]
        labels.any? { |text| text.match?(date) } && labels.any? { |text| text.match?(description) } &&
          labels.count { |text| format.column_aliases.values.any? { |pattern| text.match?(pattern) } } >= 3
      end

      def columns_for(header_row)
        columns = {}
        format.column_aliases.each do |key, pattern|
          cell = header_row.cells.find { |candidate| candidate.text.match?(pattern) }
          columns[key] = cell&.x
        end
        @ordered_columns = columns.compact.sort_by { |_key, x| x }.to_h
        columns
      end

      # A row cell belongs to the column whose header starts at or just before
      # it, and before the next column starts. This keeps a missing deposit cell
      # from being read as the balance, and a merged date+narration cell from
      # being read as the wrong amount column.
      def cell_for(row, x)
        return nil if x.nil?

        next_x = @ordered_columns.values.select { |column_x| column_x > x }.min
        cell = row.cells.find do |candidate|
          candidate.x >= x - 3 && (next_x.nil? || candidate.x < next_x - 3)
        end
        cell&.text
      end

      def build_transaction(row, columns, date)
        description = cell_for(row, columns[:description])
        # Debit/credit columns state the side of the entry, so their magnitude
        # is what matters. A balance can genuinely be negative (overdraft), so
        # its sign is kept.
        debit = parse_amount(cell_for(row, columns[:debit])).abs
        credit = parse_amount(cell_for(row, columns[:credit])).abs
        amount = credit - debit
        balance = parse_amount(cell_for(row, columns[:balance]))
        reference = cell_for(row, columns[:reference])

        Transaction.new(
          date: date,
          name: description.presence || "Imported transaction",
          amount: amount,
          reference: reference,
          balance: balance
        )
      end

      # Page headers, footers and totals have no date and must not be appended to
      # the transaction above them. Real statements repeat the column header on
      # every page and print "Closing Balance" at the end.
      def continuation?(row)
        return false if row.cells.any? { |cell| cell.text.match?(/page\s+\d+|statement|closing balance|opening balance|\btotal\b|balance\s+[bc]\/f/i) }

        row.cells.none? { |cell| parse_date(cell.text) }
      end

      def parse_date(value)
        return nil if value.blank?

        candidates = [ value.to_s.strip ]
        # A PDF may merge the date and narration into one text run; try the
        # leading date-like token as well.
        if (match = value.to_s.match(/\A(\d{1,2}[-\/.][A-Za-z0-9]{2,3}[-\/.]\d{2,4}|\d{4}-\d{2}-\d{2})/))
          candidates << match[1]
        end

        candidates.each do |candidate|
          format.date_formats.each do |date_format|
            date = Date.strptime(candidate, date_format)
            # A two-digit year parsed by %Y becomes 0026 (or another implausible
            # year); let the loop reach the explicit two-digit formats.
            return date if date.year >= 1900
          rescue Date::Error
            next
          end
        end
        nil
      end

      def parse_amount(value)
        return 0.to_d if value.blank?

        text = value.to_s.gsub(/[^\d.,\-()]/, "")
        negative = (text.start_with?("(") && text.end_with?(")")) ||
                   text.start_with?("-") || text.end_with?("-")
        text = text.delete("()").delete(",").delete("-")
        amount = text.to_d.abs
        negative ? -amount : amount
      end
  end
end
