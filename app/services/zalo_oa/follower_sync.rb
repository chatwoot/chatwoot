# Keeps a contact in step with what a Zalo OA knows about them: whether they follow the OA, and the
# OA tags they carry, which become miConnect labels. OA tags may contain spaces and capitals while
# label titles may not, so a tag is stored under its label-safe title and its original name is kept
# on the contact for pushing label changes back to the OA.
class ZaloOa::FollowerSync
  FOLLOW_KEY = 'zalo_oa_follow'.freeze
  TAG_NAMES_KEY = 'zalo_oa_tags'.freeze

  pattr_initialize [:inbox!, :contact!]

  def self.label_title(tag_name)
    title = tag_name.to_s.strip.downcase.gsub(/\s+/, '_')
    title if title.match?(RegexHelper::UNICODE_CHARACTER_NUMBER_HYPHEN_UNDERSCORE)
  end

  def record_follow(following:, source: nil, changed_at: nil)
    follows = contact.additional_attributes.fetch(FOLLOW_KEY, {})
    state = { 'following' => following, 'source' => source, 'changed_at' => changed_at&.iso8601 }.compact
    contact.update!(additional_attributes: contact.additional_attributes.merge(FOLLOW_KEY => follows.merge(inbox.id.to_s => state)))
  end

  def add_tags(tag_names)
    names = tag_names.index_by { |name| self.class.label_title(name) }.except(nil)
    return if names.empty?

    names.each_key { |title| inbox.account.labels.find_or_create_by!(title: title) }
    contact.update!(
      label_list: contact.label_list | names.keys,
      additional_attributes: contact.additional_attributes.merge(TAG_NAMES_KEY => tag_names_map.merge(names))
    )
  end

  def remove_tags(tag_names)
    titles = tag_names.filter_map { |name| self.class.label_title(name) }
    return unless titles.intersect?(contact.label_list)

    contact.update!(
      label_list: contact.label_list - titles,
      additional_attributes: contact.additional_attributes.merge(TAG_NAMES_KEY => tag_names_map.except(*titles))
    )
  end

  private

  def tag_names_map
    contact.additional_attributes.fetch(TAG_NAMES_KEY, {})
  end
end
