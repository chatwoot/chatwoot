module Captain::UrlPreserver
  URL_PATTERN = %r{https?://(?:\([^\s<>()\]]*\)|[^\s<>()\]])*(?:\([^\s<>()\]]*\)|[\p{L}\p{M}\p{N}/=&#%+$@-])}i
  URL_PLACEHOLDER_PATTERN = /__CHATWOOT_URL_\d+__/
  ALTERED_PLACEHOLDER_PATTERN = /CHATWOOT[\W_]*URL[\W_]*\d/

  private

  def protect_urls_in_messages(messages, source_texts: messages.pluck(:content))
    urls = source_texts.flat_map { |text| text.to_s.scan(URL_PATTERN) }.uniq
    return [messages, {}] if urls.empty?

    placeholders = urls.each_with_index.to_h { |url, index| [url, "__CHATWOOT_URL_#{index}__"] }
    protected_messages = messages.map do |message|
      protected_content = message[:content].to_s.gsub(URL_PATTERN) { |url| placeholders.fetch(url, url) }
      protected_content += "\n\nKeep every __CHATWOOT_URL_n__ placeholder unchanged." if message[:role] == 'system'
      message.merge(content: protected_content)
    end

    [protected_messages, placeholders]
  end

  def restore_url_placeholders(content, placeholders)
    urls_by_placeholder = placeholders.invert
    content.to_s.gsub(URL_PLACEHOLDER_PATTERN) { |placeholder| urls_by_placeholder.fetch(placeholder, placeholder) }
  end

  def safe_url_placeholder_output?(content, placeholders)
    remaining_content = content.to_s.gsub(Regexp.union(placeholders.values), ' ')

    !remaining_content.match?(URL_PATTERN) && !remaining_content.match?(ALTERED_PLACEHOLDER_PATTERN)
  end
end
