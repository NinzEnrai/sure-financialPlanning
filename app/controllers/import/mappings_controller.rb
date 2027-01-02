class Import::MappingsController < ApplicationController
  include ViewableImports
  include ImportGuestGuardable

  before_action :set_import
  before_action :require_import_editable!

  def update
    @mapping = @import.mappings.find(params[:id])

    unless allowed_mapping_params?(@mapping)
      redirect_back_or_to import_confirm_path(@import), alert: "Invalid mapping update."
      return
    end

    @mapping.update! \
      create_when_empty: create_when_empty,
      mappable: mappable,
      value: mapping_params[:value]

    redirect_back_or_to import_confirm_path(@import)
  end

  private
    def mapping_params
      params.require(:import_mapping).permit(:key, :mappable_id, :value)
    end

    def set_import
      @import = viewable_imports.find(params[:import_id])
    end

    # The submitted type fields are only checked against what the persisted
    # mapping already is. Classes are resolved from the mapping, never from the
    # request, so a tampered payload cannot target another model or raise
    # NameError from constantize.
    def allowed_mapping_params?(mapping)
      submitted = params[:import_mapping]
      return true unless submitted.respond_to?(:[])

      submitted_type = submitted[:type].presence
      return false if submitted_type.present? && submitted_type != mapping.class.name

      submitted_mappable_type = submitted[:mappable_type].presence
      expected_mappable_type = mapping.mappable_class&.name
      return false if submitted_mappable_type.present? && submitted_mappable_type != expected_mappable_type

      true
    end

    # The mapping row already declares what it maps to, so neither the target
    # class nor the mapping class comes from request params any more. Both used
    # to reach `constantize`, which resolves any constant in the application
    # and then had class methods and constants looked up on it (CWE-470).
    def mappable
      target_class = @mapping.mappable_class
      return nil unless target_class

      targets = target_class.where(family: Current.family)
      targets = targets.writable_by(Current.user) if target_class == Account

      @mappable ||= targets.find_by(id: mapping_params[:mappable_id])
    end

    def create_when_empty
      mapping_params[:mappable_id] == Import::Mapping::CREATE_NEW_KEY
    end
end
