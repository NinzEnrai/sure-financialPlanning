# Shared request and assertion helpers for the provider panel controller tests.
# Each provider test keeps its own setup, params, messages and extra assertions.
module ProviderPanelTestHelper
  def provider_panel_sync(provider, item)
    post public_send("sync_#{provider}_item_url", item, { source: "panel" }), as: :turbo_stream

    assert_turbo_stream action: "replace", target: "#{provider}-providers-panel"
    assert_includes response.body, I18n.t("settings.providers.sync_provider_in_progress")
    assert item.reload.syncing?
  end

  def provider_panel_sync_from_accounts(provider, item)
    post public_send("sync_#{provider}_item_url", item),
         headers: { "Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml", "Referer" => accounts_url }

    assert_redirected_to accounts_url
  end

  def provider_panel_update(provider, item, attributes)
    patch public_send("#{provider}_item_url", item),
          params: { "#{provider}_item": attributes },
          as: :turbo_stream

    target = "#{provider}-providers-panel"
    assert_turbo_stream action: "replace", target: target
    assert_includes response.body, %(id="#{target}")
  end

  def provider_panel_invalid_create(provider, attributes, message)
    post public_send("#{provider}_items_url"),
         params: { "#{provider}_item": attributes },
         as: :turbo_stream

    assert_turbo_stream status: :unprocessable_entity, action: "replace", target: "#{provider}-providers-panel"
    assert_includes response.body, ERB::Util.html_escape(message)
  end

  def provider_panel_create_reloads(provider, attributes)
    post public_send("#{provider}_items_url"),
         params: { "#{provider}_item": attributes },
         as: :turbo_stream

    assert_redirected_to settings_providers_path
  end

  # A redirect would be followed inside the frame and the flash lost.
  def provider_panel_modal_redirect(provider, message, params: {})
    get public_send("select_accounts_#{provider}_items_url"), params: params, headers: { "Turbo-Frame" => "modal" }

    assert_response :success
    assert_select "turbo-frame#modal turbo-stream[action=redirect][target=?]", settings_providers_path
    assert_equal message, flash[:alert]
  end
end
