# Sends a template designed in miConnect to Zalo for review: a draft is created, a template Zalo
# rejected is edited and resubmitted. The designer stores its own simple layout (header, title,
# paragraph/table blocks, buttons, and the payment, voucher or rating block of those template types);
# this maps it to Zalo's header/body/footer components.
class ZaloOa::Zbs::TemplateSubmitService
  pattr_initialize [:design!]

  def perform
    access_token = design.inbox.channel.valid_access_token
    data = if design.rejected? && design.zalo_template_id.present?
             ZaloOa::Client.edit_zbs_template(access_token, design.zalo_template_id, template)
           else
             ZaloOa::Client.create_zbs_template(access_token, template)
           end
    design.update!(status: :pending_review, zalo_template_id: data['template_id'].to_s, preview_url: data['preview_url'],
                   rejection_reason: nil, submitted_at: Time.current)
  end

  private

  def layout
    design.layout.with_indifferent_access
  end

  def template
    {
      template_name: design.name,
      template_type: design.template_type.to_s,
      tag: design.tag.to_s,
      layout: { header: { components: [header] }, body: { components: body }, footer: footer }.compact,
      params: zalo_params,
      note: design.note.presence,
      tracking_id: "design-#{design.id}"
    }.compact
  end

  def zalo_params
    design.params.map { |param| { name: param['name'], type: param['type'].to_s, sample_value: param['sample_value'].to_s } }
  end

  def header
    header = layout[:header] || {}
    return { IMAGES: { items: [attachment(header[:image])] } } if header[:type] == 'image'

    { LOGO: { light: attachment(header[:light]), dark: attachment(header[:dark]) } }
  end

  def attachment(image)
    { type: 'IMAGE', media_id: image&.dig(:media_id) }
  end

  def body
    blocks = Array(layout[:blocks]).map do |block|
      next { TABLE: { rows: block[:rows].map { |row| row.slice(:title, :value) } } } if block[:type] == 'table'

      { PARAGRAPH: { value: block[:text] } }
    end
    [{ TITLE: { value: layout[:title] } }, *blocks, type_component].compact
  end

  # Template types 3, 4 and 5 end their body with their own component.
  def type_component
    case design.template_type
    when 3 then { PAYMENT: layout[:payment].slice(:bank_code, :account_name, :bank_account, :amount, :note).compact_blank }
    when 4 then { VOUCHER: layout[:voucher].slice(:name, :condition, :start_date, :end_date, :voucher_code).compact_blank }
    when 5 then { RATING: { rating_type: 'csat', option: layout.dig(:rating, :option), items: rating_items } }
    end
  end

  def rating_items
    layout.dig(:rating, :items).map do |item|
      item.slice(:rate, :title, :question, :thanks, :description).compact_blank.merge(answers: Array(item[:answers]).compact_blank).compact_blank
    end
  end

  def footer
    buttons = Array(layout[:buttons]).map { |button| { type: button[:type].to_i, title: button[:title], content: button[:content] } }
    { components: [{ BUTTONS: { items: buttons } }] } if buttons.any?
  end
end
