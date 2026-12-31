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
end
