# Keeps the catalog details of incoming WhatsApp messages that Chatwoot does not render yet,
# so integrations can read them from the message_created webhook.
# https://developers.facebook.com/docs/whatsapp/cloud-api/webhooks/components#messages-object
module Whatsapp::IncomingCatalogMessageHelper
  ORDER_PRODUCT_ITEM_KEYS = %i[product_retailer_id quantity item_price currency].freeze

  private

  def catalog_content_attributes(message)
    content_attrs = {}

    order = whatsapp_order_attributes(message[:order])
    content_attrs[:whatsapp_order] = order if order.present?

    referred_product = referred_product_attributes(message.dig(:context, :referred_product))
    content_attrs[:whatsapp_referred_product] = referred_product if referred_product.present?

    content_attrs
  end

  def whatsapp_order_attributes(order)
    return if order.blank?

    {
      catalog_id: order[:catalog_id],
      text: order[:text],
      product_items: Array(order[:product_items]).map { |item| item.slice(*ORDER_PRODUCT_ITEM_KEYS) }
    }.compact
  end

  def referred_product_attributes(referred_product)
    return if referred_product.blank?

    {
      catalog_id: referred_product[:catalog_id],
      product_retailer_id: referred_product[:product_retailer_id]
    }.compact
  end
end
