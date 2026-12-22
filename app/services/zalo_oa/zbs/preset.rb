# The ZBS templates Tekomi designs for every account (config/zbs_template_presets.yml). Accounts cannot
# write their own template text: a design is always built from a preset plus the unit's own values, which
# are the logo or image, where each button leads, and the bank account or voucher of those presets.
class ZaloOa::Zbs::Preset
  ALL = YAML.load_file(Rails.root.join('config/zbs_template_presets.yml')).map(&:with_indifferent_access).freeze

  def self.find!(key)
    ALL.find { |preset| preset[:key] == key } || raise(ActiveRecord::RecordNotFound, "Unknown ZBS preset #{key}")
  end

  # Attributes of a ZbsTemplateDesign built from the preset `key` and the unit's values.
  def self.design_attributes(key, values)
    preset = find!(key)
    {
      name: preset[:name],
      template_type: preset[:template_type],
      tag: preset[:tag],
      note: preset[:note],
      params: preset[:params],
      layout: layout(preset, values.with_indifferent_access)
    }
  end

  def self.layout(preset, values)
    header = values[:header]
    header[:type] = preset[:header_types].first unless preset[:header_types].include?(header[:type])
    {
      preset: preset[:key],
      header: header,
      title: preset[:title],
      blocks: preset[:blocks],
      buttons: preset[:buttons].each_with_index.map { |button, index| button.merge(content: values[:button_contents][index]) },
      payment: preset[:payment]&.merge(values[:payment]),
      voucher: preset[:voucher]&.merge(values[:voucher]),
      rating: preset[:rating]
    }.compact
  end
  private_class_method :layout
end
