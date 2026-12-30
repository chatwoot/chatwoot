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
    searches = [contact.email, *phone_search_terms].compact_blank.uniq
    searches.flat_map do |term|
      Array(client.get('/wp-json/wc/v3/orders', search: term, per_page: ORDER_LIMIT, orderby: 'date', order: 'desc'))
    end
  end

  def phone_search_terms
    phone = contact.phone_number
    return [] if phone.blank?

    terms = [phone]
    digits = phone.gsub(/\D/, '')
    terms << digits if digits.present?

    parsed = TelephoneNumber.parse(phone)
    if parsed.valid?
      national_digits = parsed.national_number.to_s.gsub(/\D/, '')
      terms << national_digits if national_digits.present?
    end

    terms.compact_blank.uniq
  end

  def matches_contact?(order)
    billing = order['billing'] || {}
    email_match = contact.email.present? && billing['email'].to_s.casecmp?(contact.email)
    phone_match = WooCommerce::PhoneMatcher.match?(contact.phone_number, billing['phone'])
    email_match || phone_match
  end

  def utc_created_at(value)
    return if value.blank?

    timestamp = value.to_s
    return timestamp if timestamp.end_with?('Z') || timestamp.match?(/[+-]\d{2}:?\d{2}\z/)

    "#{timestamp}Z"
  end

  def format_order(order)
    billing = order['billing'] || {}
    {
      id: order['id'],
      number: order['number'].to_s,
      status: order['status'],
      created_at: utc_created_at(order['date_created_gmt']),
      total: order['total'],
      currency: order['currency'],
      billing_email: billing['email'],
      billing_phone: billing['phone'],
      admin_url: "#{hook.settings['store_url']}/wp-admin/admin.php?page=wc-orders&action=edit&id=#{order['id']}",
      billing: format_billing(billing),
      shipping: format_shipping(order['shipping'] || {}),
      shipping_lines: format_shipping_lines(order['shipping_lines']),
      line_items: Array(order['line_items']).map { |item| format_line_item(item) }
    }
  end

  def format_billing(billing)
    {
      first_name: billing['first_name'].to_s,
      last_name: billing['last_name'].to_s,
      company: billing['company'].to_s,
      email: billing['email'].to_s,
      phone: billing['phone'].to_s,
      address_1: billing['address_1'].to_s,
      address_2: billing['address_2'].to_s,
      city: billing['city'].to_s,
      state: billing['state'].to_s,
      postcode: billing['postcode'].to_s,
      country: billing['country'].to_s
    }
  end

  def format_shipping(shipping)
    {
      first_name: shipping['first_name'].to_s,
      last_name: shipping['last_name'].to_s,
      company: shipping['company'].to_s,
      address_1: shipping['address_1'].to_s,
      address_2: shipping['address_2'].to_s,
      city: shipping['city'].to_s,
      state: shipping['state'].to_s,
      postcode: shipping['postcode'].to_s,
      country: shipping['country'].to_s
    }
  end

  def format_shipping_lines(shipping_lines)
    Array(shipping_lines).map do |line|
      { method_title: line['method_title'].to_s, total: line['total'].to_s }
    end
  end

  def format_line_item(item)
    {
      name: item['name'],
      quantity: item['quantity'],
      total: item['total'],
      sku: item['sku'].to_s,
      image_url: item.dig('image', 'src').to_s
    }
  end
end
