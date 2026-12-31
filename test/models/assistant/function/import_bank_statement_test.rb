require "test_helper"

class Assistant::Function::ImportBankStatementTest < ActiveSupport::TestCase
  setup do
    @user = users(:family_admin)
    @fn = Assistant::Function::ImportBankStatement.new(@user)
    @openai = Provider::Openai.new("test-key")
  end

  test "model_for falls back to Setting when OPENAI_MODEL env is blank" do
    Setting.stubs(:openai_model).returns("llama3")
    with_env_overrides("OPENAI_MODEL" => "") do
      assert_equal "llama3", @fn.send(:model_for, @openai)
    end
  end

  test "model_for prefers OPENAI_MODEL env when set" do
    Setting.stubs(:openai_model).returns("llama3")
    with_env_overrides("OPENAI_MODEL" => "gpt-4o") do
      assert_equal "gpt-4o", @fn.send(:model_for, @openai)
    end
  end

  test "model_for leaves non-OpenAI providers to their own default" do
    with_env_overrides("OPENAI_MODEL" => "gpt-4o") do
      assert_nil @fn.send(:model_for, Provider::Anthropic.new("test-key"))
    end
  end

  test "refuses a pdf import whose statement the user cannot view" do
    import = create_statement_backed_import(account: accounts(:other_asset))
    stub_provider

    result = Assistant::Function::ImportBankStatement.new(users(:family_member)).call(
      "pdf_import_id" => import.id,
      "account_id" => accounts(:depository).id
    )

    assert_not result[:success]
    assert_equal "PDF import not found", result[:error]
  end

  test "allows a pdf import whose statement account is shared with the user" do
    import = create_statement_backed_import(account: accounts(:depository))
    stub_provider

    result = Assistant::Function::ImportBankStatement.new(users(:family_member)).call(
      "pdf_import_id" => import.id,
      "account_id" => accounts(:depository).id
    )

    assert result[:success]
    assert_equal 1, result[:transaction_count]
  end

  test "rejects a target account the user cannot write to" do
    import = create_statement_backed_import(account: accounts(:depository))
    stub_provider

    result = Assistant::Function::ImportBankStatement.new(users(:family_member)).call(
      "pdf_import_id" => import.id,
      "account_id" => accounts(:credit_card).id
    )

    assert_not result[:success]
    assert_equal "account_not_found", result[:error]
    available_ids = result[:available_accounts].map { |account| account[:id] }
    assert_includes available_ids, accounts(:depository).id
    assert_not_includes available_ids, accounts(:credit_card).id
  end

  test "syncs mappings after generating rows so extracted categories are kept" do
    import = create_statement_backed_import(account: accounts(:depository))
    stub_provider(transactions: [
      { date: "2024-01-15", amount: -25.0, name: "Coffee", category: "Coffee Shops" }
    ])

    result = Assistant::Function::ImportBankStatement.new(@user).call(
      "pdf_import_id" => import.id,
      "account_id" => accounts(:depository).id
    )

    assert result[:success]
    transaction_import = Import.find(result[:import_id])
    assert_equal 1, transaction_import.rows_count
    mapping = transaction_import.mappings.categories.find_by!(key: "Coffee Shops")
    assert mapping.create_when_empty?
    assert_nil mapping.mappable
  end

  private
    def create_statement_backed_import(account:)
      statement = AccountStatement.create_from_upload!(
        family: @user.family,
        account: account,
        file: uploaded_file(
          filename: "statement-#{SecureRandom.hex(4)}.pdf",
          content_type: "application/pdf",
          content: file_fixture("imports/sample_bank_statement.pdf").binread
        )
      )
      import = PdfImport.create_from_statement!(statement: statement)
      import.update!(document_type: "bank_statement")
      import
    end

    def stub_provider(transactions: [
      { date: "2024-01-15", amount: -25.0, name: "Coffee", category: "Food" }
    ])
      provider = mock("llm_provider")
      Provider::Registry.stubs(:preferred_llm_provider).returns(provider)
      provider.stubs(:extract_bank_statement).returns(
        OpenStruct.new(
          success?: true,
          data: { transactions: transactions, period: "January 2024", account_holder: "Bob" }
        )
      )
      provider
    end
end
