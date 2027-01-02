# frozen_string_literal: true

require "cgi"
# Turns an Indian bank transaction alert (SMS text or email body) into the
# amount, direction, date, account suffix and merchant the importer needs.
#
# Indian bank alerts are template-driven but every bank words them differently,
# so matching is layered: bank-specific sender hints first, then generic
# patterns shared by the major banks. The parser deliberately refuses to invent
# an amount or a direction. When either is missing it raises UnparseableError,
# and the alert is stored as failed so the owner sees it instead of a wrong
# transaction.
class BankAlert::Parser
  UnparseableError = Class.new(StandardError)

  Parsed = Data.define(
    :bank_key, :direction, :amount, :occurred_on, :payee, :reference,
    :account_last4, :balance_after, :currency
  )

  # Sender patterns cover SMS sender IDs (HDFCBK, ICICIB, SBIINB, AXISBK) and
  # email sender domains. The first match in this order wins.
  BANKS = [
    { key: "hdfc", name: "HDFC Bank", patterns: [ /\bHDFC(?:BK|BANK)?\b/i, /hdfcbank/i ] },
    { key: "icici", name: "ICICI Bank", patterns: [ /\bICICI(?:BK|BANK)?\b/i, /icicibank/i ] },
    { key: "sbi", name: "State Bank of India", patterns: [ /\bSBI(?:INB|IN|BANK)?\b/i, /sbi\.co\.in/i, /state bank of india/i ] },
    { key: "axis", name: "Axis Bank", patterns: [ /\bAXIS(?:BK|BANK)?\b/i, /axisbank/i ] },
    { key: "kotak", name: "Kotak Mahindra Bank", patterns: [ /\bKOTAK(?:B|BANK)?\b/i, /kotak(?:bank|\.com)/i ] },
    { key: "idfc_first", name: "IDFC FIRST Bank", patterns: [ /idfc/i ] },
    { key: "yes", name: "YES Bank", patterns: [ /\bYES(?:BNK|BANK)?\b/i, /yesbank/i ] },
    { key: "canara", name: "Canara Bank", patterns: [ /\bCANBNK\b/i, /canara/i ] },
    { key: "pnb", name: "Punjab National Bank", patterns: [ /\bPNB(?:BNK|BANK)?\b/i, /pnbindia/i ] },
    { key: "bob", name: "Bank of Baroda", patterns: [ /\bBOB(?:BNK|BANK|SMS)?\b/i, /bank\s*of\s*baroda/i ] },
    { key: "union", name: "Union Bank of India", patterns: [ /\bUNIONB(?:NK)?\b/i, /union\s*bank/i, /unionbankofindia/i ] },
    { key: "indusind", name: "IndusInd Bank", patterns: [ /indusind/i ] },
    { key: "federal", name: "Federal Bank", patterns: [ /\bFEDBNK\b/i, /federalbank/i, /federal bank/i ] },
    { key: "rbl", name: "RBL Bank", patterns: [ /\bRBL(?:BNK|BANK)?\b/i, /rblbank/i ] },
    { key: "au", name: "AU Small Finance Bank", patterns: [ /\bAUBANK\b/i, /au small finance/i, /au\.bank\.in/i, /\bAU\s+A\/C\b/i ] },
    { key: "hsbc", name: "HSBC India", patterns: [ /\bHSBC\b/i, /hsbc\.co\.in/i ] },
    { key: "sc", name: "Standard Chartered", patterns: [ /\bSCBANK\b/i, /standardchartered/i, /sc\.com/i ] },
    { key: "dbs", name: "DBS Bank India", patterns: [ /\bDBS(?:BNK|BANK)?\b/i, /dbs\.com/i ] },
    { key: "jupiter", name: "Jupiter", patterns: [ /jupiter\.money/i, /jupiter money/i ] },
    { key: "fi", name: "Fi Money", patterns: [ /\bfi\.money\b/i, /fi money/i ] },
    { key: "paytm", name: "Paytm Payments Bank", patterns: [ /paytm/i ] }
  ].freeze

  STRONG_DEBIT = /\b(?:debited|debit|withdrawn|withdrawal|paid|spent|purchase|sent|transferred)\b/i
  STRONG_CREDIT = /\b(?:credited|deposited|deposit|received|refund(?:ed)?|cashback)\b|\bcredit\s+of\b/i

  # A refund/cashback credited for an earlier purchase is a credit alert even
  # though the text mentions the original purchase. Only an actual money-out
  # verb marks a second, debit-side transaction in the same message.
  CREDIT_REWARD = /\b(?:cashback|refund(?:ed)?)\b/i
  DEBIT_ACTION = /\b(?:debited|withdrawn|paid|spent|sent|transferred)\b/i

  # Weak indicators only settle a tie; a strong debit/credit word above always
  # wins, so "payment received" stays a credit even though it contains "payment".
  DEBIT_WORDS = [
    /\bdebited\b/i, /\bwithdrawn\b/i, /\bpaid\b/i, /\bspent\b/i, /\bpurchase\b/i,
    /\bsent\b/i, /\bpayment\b/i, /\bused\b/i, /\btransaction\s+amount\b/i,
    /\bDr\b/, /\bdebited\b/i
  ].freeze
  CREDIT_WORDS = [
    /\bcredited\b/i, /\bdeposited\b/i, /\breceived\b/i, /\brefund(?:ed)?\b/i,
    /\bcashback\b/i, /\bcredit\s+of\b/i
  ].freeze

  AMOUNT = /(?:Rs\.?|INR|₹)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)/i
  PLAIN_AMOUNT = /\b([0-9]{1,3}(?:,[0-9]{2,3})+(?:\.[0-9]{1,2})?|[0-9]+\.[0-9]{2})\b/
  BALANCE = /\b(?:Avl(?:\.|able)?\s*Bal(?:ance)?|Available\s+Balance|Bal(?:ance)?)\b\s*(?::|=)?\s*(?:Rs\.?|INR|₹)?\s*(-?[0-9][0-9,]*(?:\.[0-9]{1,2})?)/i

  DATE_DMY = /\b(\d{1,2})[-\/.](\d{1,2})[-\/.](\d{2,4})\b/
  DATE_D_MON_Y = /\b(\d{1,2})[-\s](Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*[-\s,]+(\d{2,4})\b/i
  DATE_MON_D_Y = /\b(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*[-\s](\d{1,2})[,\s-]+(\d{2,4})\b/i

  LAST4_PATTERNS = [
    # A grouped masked number such as "4001 XXXX XXXX 6002" or a long mask
    # such as "XXXXXXXX4321": capture the final group, not the leading digits.
    /(?<![A-Za-z0-9])(?:\d{2,}[\s\-]?)?(?:[x*•]{2,}[\s\-]?)+(\d{4})(?![0-9A-Za-z])/i,
    /\b(?:a\/c|ac|acc|account|card|ace)\b\s*(?:no\.?|number|num)?\s*[:#]?\s*(?:[x*•]+\s*)?(\d{4})\b(?![\s\-]*[x*•]{2,})/i,
    /\bending\s+(?:with\s+|in\s+)?(?:[x*•]+\s*)*(\d{4})\b/i,
    /\b\d{3}x{3,}(\d{4})\b/i,
    /\b(?:a\/c|ac|acc|account|card)\b\s*(?:no\.?|number|num)?\s*[:#]?\s*(\d{6,})\b/i
  ].freeze

  REFERENCE_PATTERNS = [
    /\bUPI\/(?:DR|CR)\/(\d{6,})\b/i,
    /\bUPI\s*(?:ref(?:erence)?\.?\s*(?:no\.?|number|id)?|txn\s*id|transaction\s*id)\s*[:#\-]?\s*([A-Za-z0-9]{6,})\b/i,
    /\b(?:ref(?:erence)?|rrn|utr|umrn)\b\s*(?:no\.?|number|id)?\s*[:#\-]?\s*([A-Za-z0-9]{6,})\b/i,
    /\b(?:txn|transaction)\s*(?:no\.?|id|ref(?:erence)?)\s*[:#\-]?\s*([A-Za-z0-9]{6,})\b/i
  ].freeze

  PAYEE_PATTERNS = [
    /\bUPI\/(?:DR|CR)\/\d{6,}\/([^\/\n,;.]{2,60})/i,
    /(?:VPA|UPI\s*ID)\s*[:#\-]?\s*([A-Za-z0-9._%+\-]+@[A-Za-z][A-Za-z0-9.\-]+)/i,
    /UPI\s*[:\-]?\s*(?:to|towards)\s+([^\n,;.]{2,60})/i,
    /(?:paid|sent|transferred|debited)\s+(?:to|towards)\s+([^\n,;.]{2,60})/i,
    /(?:credited|received|deposited)\s+(?:from|by)\s+([^\n,;.]{2,60})/i,
    /\btowards\s+([^\n,;.]{2,60})/i,
    /\bfor\s+payment\s+to\s+([^\n,;.]{2,60})/i,
    /(?:credited|received|deposited)\b[^\n]{0,100}?\bfrom\s+([^\n,;.]{2,60})/i,
    /(?:at|to)\s+([A-Za-z][A-Za-z0-9&'._\- ]{2,50})(?:\s+(?:on|via|using|through)\b|[,.;]|$)/i,
    /Info\s*[:\-]\s*([^\n.;]{2,80})/i
  ].freeze

  # The transaction narration (UPI reference, merchant and any bank suffix, or
  # an NEFT reference and sender) is what rules should see. The payee stays
  # short for display, while the entry name uses this fuller text.
  NARRATION_MARKERS = [
    /\btowards\s+/i,
    /\bon account of\s+/i,
    /\bInfo:\s+/i,
    /\bfor payment to\s+/i
  ].freeze

  # The narration ends before the balance, a security/footer sentence, a date
  # clause or the transfer mode. Indian alerts put those after the narration.
  NARRATION_END = /(?:\.\s*(?=Available|Avl|Bal(?:ance)?\b|The available|Dont|Don't|Please|Check|This|Your|Warm|Regards|UPI Reference|UMRN)|\.\s*$|\s+on\s+\d{1,2}\b|\s+via\s+|\s+by\s+Sender\b)/i

  VPA = /([A-Za-z0-9._%+\-]{2,}@[A-Za-z][A-Za-z0-9.\-]+)/

  def self.parse(text, sender: nil, received_at: nil)
    new(text, sender: sender, received_at: received_at).parse
  end

  def self.transaction_narration(text)
    new(text).transaction_narration
  end

  def self.bank_name(key)
    BANKS.find { |bank| bank[:key] == key.to_s }&.fetch(:name) || "Bank"
  end

  def self.bank_options
    BANKS.map { |bank| [ bank[:name], bank[:key] ] } + [ [ "Other or unknown bank", "unknown" ] ]
  end

  def initialize(text, sender: nil, received_at: nil)
    @text = normalize(text)
    @sender = sender.to_s
    @received_at = received_at || Time.current
  end

  def parse
    if STRONG_DEBIT.match?(text) && STRONG_CREDIT.match?(text)
      # Cashback/refund lines frequently sit beside the real debit. They are
      # not a second transaction; keep the debit and let the importer record it.
      unless cashback_credit_with_debit? || standalone_credit_reward?
        raise UnparseableError, "alert appears to contain more than one transaction"
      end
    end

    direction = detect_direction
    raise UnparseableError, "no debit or credit wording found" if direction.blank?

    amount = detect_amount(direction)
    raise UnparseableError, "no transaction amount found" if amount.nil?

    Parsed.new(
      bank_key: detect_bank_key,
      direction: direction,
      amount: amount,
      occurred_on: detect_date,
      payee: detect_payee,
      reference: detect_reference,
      account_last4: detect_last4(direction),
      balance_after: detect_balance,
      currency: detect_currency
    )
  end

  # The full bank narration for the ledger entry name, or nil when the alert
  # has no recognizable narration marker (the importer then falls back to the
  # short payee).
  def transaction_narration
    return @transaction_narration if defined?(@transaction_narration)

    @transaction_narration = extract_transaction_narration
  end

  private
    attr_reader :text, :sender, :received_at

    def normalize(value)
      text = value.to_s.dup.force_encoding(Encoding::UTF_8).scrub(" ")
      text = text.gsub(/<br\s*\/?>/i, "\n").gsub(/<\/(?:p|div|tr|td)>/i, "\n").gsub(/<[^>]+>/, " ")
      text = CGI.unescapeHTML(text) if text.include?("<") || text.include?("&")
      text.gsub(/\r\n?/, "\n").gsub(/[ \t]+/, " ").strip
    end

    # The sender is authoritative: an HDFC SMS that says "AXIS MUTUAL FUND
    # REDEMPTION" is still an HDFC alert. Only when the sender is unrecognised
    # does the body get a say.
    def detect_bank_key
      match_bank(sender) || match_bank(text) || "unknown"
    end

    def match_bank(value)
      return nil if value.blank?

      BANKS.find { |bank| bank[:patterns].any? { |pattern| value.match?(pattern) } }&.fetch(:key)
    end

    def cashback_credit_with_debit?
      STRONG_DEBIT.match?(text) && CREDIT_REWARD.match?(text) && DEBIT_ACTION.match?(text)
    end

    # "Refund ... credited ... for your purchase" has a credit verb and only the
    # original purchase as context: it is a credit, not the debit it resembles.
    def standalone_credit_reward?
      CREDIT_REWARD.match?(text) && STRONG_CREDIT.match?(text) && !DEBIT_ACTION.match?(text)
    end

    def detect_direction
      return "credit" if standalone_credit_reward?
      return "debit" if cashback_credit_with_debit?

      if STRONG_DEBIT.match?(text) && !STRONG_CREDIT.match?(text)
        "debit"
      elsif STRONG_CREDIT.match?(text) && !STRONG_DEBIT.match?(text)
        "credit"
      else
        debit_hits = DEBIT_WORDS.count { |pattern| text.match?(pattern) }
        credit_hits = CREDIT_WORDS.count { |pattern| text.match?(pattern) }
        return "debit" if debit_hits > credit_hits
        return "credit" if credit_hits > debit_hits
        nil
      end
    end

    def detect_amount(direction)
      body = text_without_balance
      candidates = scan_amounts(body, AMOUNT)
      candidates = scan_amounts(body, PLAIN_AMOUNT) if candidates.empty?
      return nil if candidates.empty?

      raw = if candidates.one?
        candidates.first.first
      else
        nearest_candidate(candidates, direction_position(direction))
      end
      parse_decimal(raw)
    end

    def scan_amounts(body, pattern)
      candidates = []
      body.scan(pattern) do
        match = Regexp.last_match
        candidates << [ match[1], match.begin(0) ]
      end
      candidates
    end

    def direction_position(direction)
      pattern = direction == "debit" ? STRONG_DEBIT : STRONG_CREDIT
      text.index(pattern)
    end

    def nearest_candidate(candidates, position)
      return candidates.first.first if position.nil?

      candidates.min_by { |_, offset| (offset - position).abs }.first
    end

    def parse_decimal(raw, allow_negative: false)
      text = raw.to_s.delete(",")
      negative = text.start_with?("-")
      value = BigDecimal(text.delete("-"))
      return nil if value > 100_000_000_000
      return nil if value.zero? || (!allow_negative && negative)

      (negative ? -value : value)
    rescue ArgumentError
      nil
    end

    def text_without_balance
      text.gsub(BALANCE) { |match| " " * match.length }
    end

    def detect_date
      parsed = parse_date
      return received_at.to_date if parsed.nil?

      plausible_date?(parsed) ? parsed : received_at.to_date
    end

    def parse_date
      if (match = text.match(DATE_DMY))
        build_date(match[1], match[2], match[3])
      elsif (match = text.match(DATE_D_MON_Y))
        build_date(match[1], month_number(match[2]), match[3])
      elsif (match = text.match(DATE_MON_D_Y))
        build_date(match[2], month_number(match[1]), match[3])
      end
    end

    def build_date(day, month, year)
      return nil if month.nil?

      year = year.to_i
      year += 2000 if year < 100
      Date.new(year, month.to_i, day.to_i)
    rescue Date::Error
      nil
    end

    def month_number(name)
      short = name.to_s.downcase[0, 3]
      Date::ABBR_MONTHNAMES.each_with_index do |month, index|
        return index if month.present? && month.downcase == short
      end
      nil
    end

    def plausible_date?(date)
      date.between?(received_at.to_date - 120, received_at.to_date + 2)
    end

    # Some alerts name a sender account and a credited/receiving account. The
    # one the transaction happened on is the one nearest the verb, so collect
    # every match instead of returning the first.
    def detect_last4(direction)
      candidates = []
      LAST4_PATTERNS.each do |pattern|
        text.scan(pattern) do
          match = Regexp.last_match
          candidates << [ match[1], match.begin(0) ]
        end
      end
      return nil if candidates.empty?

      value = if candidates.one?
        candidates.first.first
      else
        nearest_candidate(candidates, direction_position(direction))
      end
      value.to_s[-4..]
    end

    def detect_reference
      REFERENCE_PATTERNS.each do |pattern|
        match = text.match(pattern)
        return match[1] unless ignored_reference?(match && match[1])
      end

      if text.match?(/\bUPI\b/i) && (match = text.match(/\b(\d{12})\b/))
        return match[1]
      end

      nil
    end

    def ignored_reference?(value)
      value.blank? || value.match?(/\A(?:UPI|INR|BANK|ACCOUNT)\z/i)
    end

    def detect_payee
      PAYEE_PATTERNS.each do |pattern|
        match = text.match(pattern)
        next unless match

        payee = clean_payee(match[1])
        return payee if payee.present?
      end

      return clean_payee(text.match(VPA)[1]) if text.match?(VPA)
      nil
    end

    def clean_payee(value)
      payee = value.to_s.strip.gsub(/[[:space:]]+/, " ")
      payee = payee.sub(/\s+(?:on|via|using|through|ref(?:erence)?|upi|txn|transaction)\b.*\z/i, "")
      payee = payee.sub(/[,.;:]+\z/, "").strip
      payee = payee.sub(/\A(?:SALARY|UPI|NEFT|IMPS|RTGS|POS|ATM|NACH)[\s-]+/i, "")
      payee = payee.sub(/\A(?:PYU|PAYU|RAZ|RAZORPAY)\*?\s*/i, "")
      payee = prefer_named_segment(payee) if payee.include?("/")

      return nil if payee.length < 2
      return nil if payee.match?(/\A[\d\s\-*Xx•]+\z/)
      return nil if payee.match?(/\A(?:your|the|a|an|account|acc|a\/c|rs\.?|inr|pay|unsubscribe|click|privacy|view)\b/i)

      payee[0, 80].strip
    end

    def extract_transaction_narration
      NARRATION_MARKERS.each do |marker|
        marker_match = text.match(marker)
        next unless marker_match

        remainder = marker_match.post_match
        end_match = remainder.match(NARRATION_END)
        value = end_match ? remainder[0...end_match.begin(0)] : remainder
        value = value.to_s.gsub(/[[:space:]]+/, " ").strip.sub(/[,.;:]+\z/, "").strip
        return value if value.length >= 2
      end

      nil
    end

    # HDFC-style emails put the merchant last in "Info: UPI/9876543210/Swiggy".
    def prefer_named_segment(payee)
      segments = payee.split("/").map(&:strip).reject(&:blank?)
      named = segments.reverse.find { |segment| segment.match?(/[A-Za-z]{3,}/) }
      named || payee
    end

    def detect_balance
      # A "Minimum Balance" / "Average Balance" footer can follow the real
      # balance. Prefer an explicit Available/Avl label where present; fall
      # back to the last balance-shaped match.
      matches = text.to_enum(:scan, BALANCE).map { Regexp.last_match }
      preferred = matches.select { |match| match[0].match?(/\b(?:Avl|Available)\b/i) }
      match = (preferred.presence || matches).last
      parse_decimal(match[1], allow_negative: true) if match
    end

    def detect_currency
      match = text.match(/\b(USD|GBP|EUR|AED|SGD|CAD|AUD)\b/i)
      match ? match[1].upcase : "INR"
    end
end
