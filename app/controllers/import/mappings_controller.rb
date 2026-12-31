class Import::MappingsController < ApplicationController
  include ImportGuestGuardable

  before_action :set_import
  before_action :require_import_editable!

  def update
    mapping = @import.mappings.find(params[:id])

    unless allowed_mapping_params?(mapping)
      redirect_back_or_to import_confirm_path(@import), alert: "Invalid mapping update."
      return
    end

    mapping.update! \
      create_when_empty: create_when_empty(mapping),
      mappable: mappable(mapping),
      value: mapping_params[:value]

    redirect_back_or_to import_confirm_path(@import)
  end

  private
    def mapping_params
      params.require(:import_mapping).permit(:type, :key, :mappable_id, :mappable_type, :value)
    end

    def set_import
      @import = Current.family.imports.find(params[:import_id])
    end

    # The submitted type fields are only checked against what the persisted
    # mapping already is. Classes are resolved from the mapping, never from the
    # request, so a tampered payload cannot target another model or raise
    # NameError from constantize.
    def allowed_mapping_params?(mapping)
      submitted_type = mapping_params[:type].presence
      return false if submitted_type.present? && submitted_type != mapping.class.name

      submitted_mappable_type = mapping_params[:mappable_type].presence
      expected_mappable_type = mapping.mappable_class&.name
      return false if submitted_mappable_type.present? && submitted_mappable_type != expected_mappable_type

      true
    end

    def mappable(mapping)
      mappable_class = mapping.mappable_class
      return nil unless mappable_class
      return nil if create_when_empty(mapping)

      @mappable ||= mappable_class.find_by(id: mapping_params[:mappable_id], family: Current.family)
    end

    def create_when_empty(mapping)
      mapping_params[:mappable_id] == mapping.class::CREATE_NEW_KEY
    end
end
