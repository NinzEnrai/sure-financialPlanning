require "test_helper"

class Import::MappingsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)

    @import = imports(:transaction)
  end

  test "updates mapping" do
    mapping = import_mappings(:one)
    new_category = categories(:income)

    patch import_mapping_path(@import, mapping), params: {
      import_mapping: {
        mappable_type: "Category",
        mappable_id: new_category.id,
        key: "Food"
      }
    }

    mapping.reload

    assert_equal new_category, mapping.mappable
    assert_equal "Food", mapping.key

    assert_redirected_to import_confirm_path(@import)
  end

  test "a member can only map to accounts they can write to" do
    sign_in users(:family_member)
    mapping = @import.mappings.create!(type: "Import::AccountMapping", key: "Checking", create_when_empty: true)
    pick = ->(account_id) do
      patch import_mapping_path(@import, mapping), params: { import_mapping: { mappable_id: account_id, key: "Checking" } }
      mapping.reload.mappable
    end

    assert_nil pick.call(accounts(:credit_card).id), "shared read only"
    assert_nil pick.call(accounts(:investment).id), "not shared"
    assert_response :unprocessable_entity
    assert_equal accounts(:depository), pick.call(accounts(:depository).id)
  end

  # mappable_type and type used to reach `constantize` straight from request
  # params, so any constant in the app could be resolved and have class methods
  # called on it. The mapping row decides the target class now; a submitted
  # type that disagrees with the row is rejected before anything changes.
  test "rejects a mappable_type that is not an importable mapping target without changing the mapping" do
    mapping = import_mappings(:one)

    assert_nothing_raised do
      patch import_mapping_path(@import, mapping), params: {
        import_mapping: {
          mappable_type: "User",
          mappable_id: users(:family_admin).id,
          key: "Food"
        }
      }
    end

    assert_redirected_to import_confirm_path(@import)
    assert_equal "Invalid mapping update.", flash[:alert]
    assert_equal mapping.attributes, mapping.reload.attributes
  end

  test "rejects a mapping type that is not an importable mapping class without changing the mapping" do
    mapping = import_mappings(:one)

    assert_nothing_raised do
      patch import_mapping_path(@import, mapping), params: {
        import_mapping: {
          type: "Family",
          mappable_type: "Category",
          mappable_id: categories(:income).id,
          key: "Food"
        }
      }
    end

    assert_redirected_to import_confirm_path(@import)
    assert_equal "Invalid mapping update.", flash[:alert]
    assert_equal mapping.attributes, mapping.reload.attributes
  end

  test "rejects a mismatched mappable_type without changing the mapping" do
    mapping = import_mappings(:one)

    patch import_mapping_path(@import, mapping), params: {
      import_mapping: {
        type: "Import::CategoryMapping",
        mappable_type: "Tag",
        mappable_id: tags(:one).id,
        key: mapping.key
      }
    }

    assert_redirected_to import_confirm_path(@import)
    assert_equal "Invalid mapping update.", flash[:alert]
    assert_equal mapping.attributes, mapping.reload.attributes
  end

  test "rejects a mismatched mapping type without changing the mapping" do
    mapping = import_mappings(:one)

    patch import_mapping_path(@import, mapping), params: {
      import_mapping: {
        type: "Import::TagMapping",
        mappable_type: "Category",
        mappable_id: categories(:income).id,
        key: mapping.key
      }
    }

    assert_redirected_to import_confirm_path(@import)
    assert_equal "Invalid mapping update.", flash[:alert]
    assert_equal mapping.attributes, mapping.reload.attributes
  end

  test "rejects invalid mapping and mappable type constants without raising" do
    mapping = import_mappings(:one)

    patch import_mapping_path(@import, mapping), params: {
      import_mapping: {
        type: "NotARealMappingClass",
        mappable_type: "Category",
        mappable_id: categories(:income).id,
        key: mapping.key
      }
    }
    assert_redirected_to import_confirm_path(@import)
    assert_equal mapping.attributes, mapping.reload.attributes

    patch import_mapping_path(@import, mapping), params: {
      import_mapping: {
        type: "Import::CategoryMapping",
        mappable_type: "NotARealModel",
        mappable_id: categories(:income).id,
        key: mapping.key
      }
    }
    assert_redirected_to import_confirm_path(@import)
    assert_equal mapping.attributes, mapping.reload.attributes
  end

  test "keeps create-new selection working for category mappings" do
    mapping = import_mappings(:one)

    patch import_mapping_path(@import, mapping), params: {
      import_mapping: {
        type: "Import::CategoryMapping",
        mappable_type: "Category",
        mappable_id: Import::CategoryMapping::CREATE_NEW_KEY,
        key: mapping.key
      }
    }

    assert_redirected_to import_confirm_path(@import)
    mapping.reload
    assert mapping.create_when_empty?
    assert_nil mapping.mappable
  end

  test "marks the mapping for creation when the picker asks for a new resource" do
    mapping = import_mappings(:one)

    patch import_mapping_path(@import, mapping), params: {
      import_mapping: {
        mappable_type: "Category",
        mappable_id: Import::Mapping::CREATE_NEW_KEY,
        key: "Food"
      }
    }

    mapping.reload
    assert mapping.create_when_empty, "the create-new sentinel must still set create_when_empty"
    assert_nil mapping.mappable
  end
end
