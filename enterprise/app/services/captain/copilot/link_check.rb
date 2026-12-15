# Removes the links in a draft answer that no known text contains, so every link Copilot shows comes from a tool result,
# a message or the instructions. A chart marker written as a link keeps its brackets, so its chart is still attached.
class Captain::Copilot::LinkCheck
  DESTINATION = /\s*(?:<(?<angled>[^<>\n]*)>|(?<target>[^\s()]*(?:\([^\s()]*\)[^\s()]*)*))/
  TITLE = /(?:\s+(?:"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'|\((?:[^()\\]|\\.)*\)))?\s*/
  URL_ATTRIBUTE = /(?<![\w-])(?:href|src|srcset|poster|action|formaction|background|data)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+))/i

  NOT_MARKER = /(?!#{Captain::Copilot::Chart::MARKER})/
  CODE = /(?<code>^\ {0,3}```(?:#{NOT_MARKER}.)*?^\ {0,3}```|`(?:#{NOT_MARKER}[^`])+`)/m
  # Code, kept as written, a markdown link or image, an autolink, an HTML link or image, or a bare URL without its closing punctuation.
  LINK = %r{
    #{CODE}
    | (?<inline>!?\[(?<text>[^\]]*)\]\(#{DESTINATION}#{TITLE}\))
    | <(?<autolink>[a-z][a-z0-9+.-]{1,31}:[^\s<>]*)>
    | <(?<email>[^\s<>@]+@[^\s<>]+)>
    | (?<open><a\b(?<attributes>[^>]*)>)(?<anchor_text>(?:(?!<a\b).)*?)(?<close></a\s*>)
    | <(?:a|img)\b(?<attributes>[^>]*)>
    | (?<url>(?:https?:|(?<![\w/:]))//[^\s<>()\[\]]*[^\s<>()\[\].,;:!?'"])
  }xim
  DEFINITION = /
    ^\ {0,3}\[(?<label>[^\]]+)\]:[ \t]*\n?[ \t]*(?:<(?<angled>[^<>\n]*)>|(?<target>\S+))
    (?:[ \t]+(?:"[^"\n]*"|'[^'\n]*'|\([^()\n]*\)))?[ \t]*$\n?
  /x
  DEFINITION_OR_CODE = /#{CODE}|#{DEFINITION}/
  REFERENCE = /#{CODE}|!?\[(?<text>[^\]]*)\]\[(?<label>[^\]]*)\]/
  # The tools link to dashboard pages by path and to help center articles and sources by full URL. Any other target, such
  # as a word the instructions contain, is not a link the agent can open.
  TARGET = %r{\A(?:/app/accounts/|(?i:https?)://)}
  ESCAPED = /#{Captain::Copilot::Chart::MARKER}|[\[\]<]/
  PASSES = 5

  def initialize(known_texts, run_id:)
    @known = known_texts.join("\n")
    @run_id = run_id
  end

  def strip(draft)
    @removed = []
    content = draft
    PASSES.times do
      stripped = strip_links(strip_references(content))
      break if stripped == content

      content = stripped
    end
    content = escape_links(content) if unknown_links?(content)
    Rails.logger.info "[Copilot] run #{@run_id} removed #{@removed.size} unknown links: #{@removed.join(', ')}" if @removed.any?
    content
  end

  private

  def strip_links(content)
    content.gsub(LINK) do |link|
      match = Regexp.last_match
      next link if match[:code]

      found = target_of(match)
      next kept(match, link) if known?(found)

      @removed << (match[:email] ? 'email' : found)
      replacement(match)
    end
  end

  def target_of(match)
    return match[:angled] || match[:target] if match[:inline]
    return attribute_url(match[:attributes]) if match[:attributes]

    match[:autolink] || match[:url] || "mailto:#{match[:email]}"
  end

  def kept(match, link)
    match[:anchor_text] ? "#{match[:open]}#{strip_links(match[:anchor_text])}#{match[:close]}" : link
  end

  def replacement(match)
    return unlinked(match[:text]) if match[:inline]

    match[:email] || match[:anchor_text] || ''
  end

  # A reference link works only while its definition is there, so an unknown definition goes and its references become text.
  # The first definition of a label is the one that counts.
  def strip_references(content)
    labels = []
    defined = []
    content = content.gsub(DEFINITION_OR_CODE) do |definition|
      match = Regexp.last_match
      match[:code] ? definition : strip_definition(match, labels, defined)
    end
    labels.empty? ? content : unlink_references(content, labels)
  end

  def strip_definition(match, labels, defined)
    label = normalize(match[:label])
    found = match[:angled] || match[:target]
    known = known?(found)
    labels << label unless known || defined.include?(label)
    defined << label
    return match[0] if known

    @removed << found
    ''
  end

  def unlink_references(content, labels)
    content.gsub(REFERENCE) do |reference|
      match = Regexp.last_match
      next reference if match[:code]

      labels.include?(normalize(match[:label].presence || match[:text])) ? unlinked(match[:text]) : reference
    end
  end

  # The panel renders the text between chart markers separately, so each part is parsed on its own.
  def unknown_links?(content)
    content.split(Captain::Copilot::Chart::MARKER).any? { |part| unknown_link_nodes?(part) }
  end

  def unknown_link_nodes?(content)
    CommonMarker.render_doc(content).walk.any? do |node|
      case node.type
      when :link, :image then !known?(node.url)
      when :inline_html, :html then node.string_content.scan(URL_ATTRIBUTE).any? { |url| !known?(url.compact.first) }
      else false
      end
    end
  end

  def escape_links(content)
    @removed << 'all links'
    content.gsub(ESCAPED) { |text| text.match?(Captain::Copilot::Chart::MARKER) ? text : "\\#{text}" }
  end

  def known?(found)
    # A known link must end where this one ends, so conversations/12 does not pass because conversations/123 is known.
    found.to_s.match?(TARGET) && @known.match?(/#{Regexp.escape(found)}(?![\w-])/)
  end

  def attribute_url(attributes)
    urls = attributes.scan(URL_ATTRIBUTE).map { |url| url.compact.first.to_s }
    urls.find { |url| !known?(url) } || urls.first.to_s
  end

  def normalize(label)
    label.to_s.strip.gsub(/\s+/, ' ').downcase
  end

  def unlinked(text)
    marker = "[#{text}]"
    marker.match?(Captain::Copilot::Chart::MARKER) ? marker : text
  end
end
