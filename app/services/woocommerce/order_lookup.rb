class WooCommerce::OrderLookup
  ORDER_LIMIT = 50

  def initialize(hook:, contact:)
    @hook = hook
    @contact = contact
  end

  def perform
    orders = customer_orders + searched_orders
    orders.uniq { |order| order['id'] }
          .select { |order| matches_contact?(order) }
          .sort_by { |order| order['date_created_gmt'].to_s }
          .reverse
          .first(ORDER_LIMIT)
          .map { |order| format_order(order) }
  end

  private

  attr_reader :hook, :contact

  def client
    @client ||= WooCommerce::Client.new(hook: hook)
  end

  def customer_orders
    return [] if contact.email.blank?

    customers = Array(client.get('/wp-json/wc/v3/customers', email: contact.email))
    customers.flat_map do |customer|
      Array(client.get('/wp-json/wc/v3/orders', customer: customer['id'], per_page: ORDER_LIMIT, orderby: 'date', order: 'desc'))
    end
  end

  def searched_orders
    searches = [contact.email, contact.phone_number].compact_blank
    searches.flat_map do |term|
      Array(client.get('/wp-json/wc/v3/orders', search: term, per_page: ORDER_LIMIT, orderby: 'date', order: 'desc'))
    end
  end

  def matches_contact?(order)
    billing = order['billing'] || {}
    email_match = contact.email.present? && billing['email'].to_s.casecmp?(contact.email)
    phone_match = WooCommerce::PhoneMatcher.match?(contact.phone_number, billing['phone'])
    email_match || phone_match
  end

  def format_order(order)
    {
      id: order['id'],
      number: order['number'].to_s,
      status: order['status'],
      created_at: order['date_created_gmt'],
      total: order['total'],
      currency: order['currency'],
      billing_email: order.dig('billing', 'email'),
      billing_phone: order.dig('billing', 'phone'),
      admin_url: "#{hook.settings['store_url']}/wp-admin/admin.php?page=wc-orders&action=edit&id=#{order['id']}",
      line_items: Array(order['line_items']).map do |item|
        { name: item['name'], quantity: item['quantity'], total: item['total'] }
      end
    }
  end
end
