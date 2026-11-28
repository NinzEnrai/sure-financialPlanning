# frozen_string_literal: true

require "hexapdf"
require "stringio"

# Removes the password from a bank e-statement before the AI providers read it.
# Indian banks often send a password-protected PDF, and both OpenAI and Anthropic
# receive raw PDF bytes, so the password has to be stripped first rather than
# passed to the model.
module Pdf::Decryptor
  Error = Class.new(StandardError)
  InvalidPassword = Class.new(Error)

  def self.decrypt(content, password)
    document = HexaPDF::Document.new(io: StringIO.new(content.to_s), decryption_opts: { password: password.to_s })
    return content unless document.encrypted?

    document.encrypt(name: nil)
    output = StringIO.new
    document.write(output)
    output.string
  rescue HexaPDF::EncryptionError
    raise InvalidPassword, "Could not open the password-protected PDF. Check the statement password."
  rescue HexaPDF::Error => e
    raise Error, "Could not read the PDF: #{e.message}"
  end
end
