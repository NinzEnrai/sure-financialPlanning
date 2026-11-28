require "test_helper"

class Pdf::DecryptorTest < ActiveSupport::TestCase
  test "removes the password so the AI providers can read the statement" do
    encrypted = encrypted_pdf("secret")

    decrypted = Pdf::Decryptor.decrypt(encrypted, "secret")

    assert_not HexaPDF::Document.new(io: StringIO.new(decrypted)).encrypted?
    assert_includes PDF::Reader.new(StringIO.new(decrypted)).pages.first.text, "Statement line"
  end

  test "returns an unencrypted PDF unchanged" do
    plain = encrypted_pdf("secret")
    plain = Pdf::Decryptor.decrypt(plain, "secret")

    assert_equal plain, Pdf::Decryptor.decrypt(plain, "secret")
  end

  test "raises a clear error for a wrong password" do
    assert_raises(Pdf::Decryptor::InvalidPassword) do
      Pdf::Decryptor.decrypt(encrypted_pdf("secret"), "wrong")
    end
  end

  private
    def encrypted_pdf(password)
      document = HexaPDF::Document.new
      page = document.pages.add
      page.canvas.font("Helvetica", size: 12).text("Statement line Rs 100", at: [ 50, 700 ])
      io = StringIO.new
      document.encrypt(algorithm: :aes, key_length: 128, user_password: password, owner_password: password, permissions: [ :print, :extract_content ])
      document.write(io)
      io.string
    end
end
