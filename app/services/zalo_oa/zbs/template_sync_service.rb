# Mirrors the OA's approved (ENABLE) ZBS templates onto the channel. The list endpoint only returns
# names and ids, so each template's params, tag and price come from one detail call per template.
class ZaloOa::Zbs::TemplateSyncService
  PAGE_SIZE = 100

  pattr_initialize [:channel!]

  def perform
    templates = fetch_template_ids.map { |template_id| normalize(ZaloOa::Client.zbs_template_info(access_token, template_id)) }
    # rubocop:disable Rails/SkipsModelValidations
    channel.update_columns(zbs_templates: templates, zbs_templates_synced_at: Time.current)
    # rubocop:enable Rails/SkipsModelValidations
    templates
  end

  private

  def access_token
    @access_token ||= channel.valid_access_token
  end

  def fetch_template_ids
    ids = []
    loop do
      page = ZaloOa::Client.list_zbs_templates(access_token, offset: ids.size, limit: PAGE_SIZE)
      ids.concat(page[:templates].map { |template| template['templateId'].to_s })
      break if page[:templates].size < PAGE_SIZE || ids.size >= page[:total]
    end
    ids
  end

  def normalize(detail)
    {
      'id' => detail['templateId'].to_s,
      'name' => detail['templateName'],
      'status' => detail['status'],
      'tag' => detail['templateTag'],
      'quality' => detail['templateQuality'],
      'price' => detail['price_sdt'] || detail['price'],
      'preview_url' => detail['previewUrl'],
      'params' => Array(detail['listParams']).map do |param|
        param.slice('name', 'require', 'type', 'maxLength', 'minLength', 'acceptNull')
      end,
      'buttons' => Array(detail['listButtons'])
    }
  end
end
