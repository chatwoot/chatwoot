class PortalArticleMarkdownRenderer < CommonMarker::HtmlRenderer
  include MarkdownRendererUrlSanitizer
  include MarkdownCodeBlockRenderer
  include PortalImageHelper

  CONFIG_PATH = Rails.root.join('config/markdown_embeds.yml')

  def self.config
    @config ||= YAML.load_file(CONFIG_PATH)
  end

  def self.embed_regexes
    @embed_regexes ||= config.transform_values { |embed_config| Regexp.new(embed_config['regex']) }
  end

  # Matches columnResizing({ cellMinWidth: 50 }) in @chatwoot/prosemirror-schema
  # so cells without an explicit colwidth render the same minimum here as in the editor.
  TABLE_CELL_MIN_WIDTH_PX = 50
  COLWIDTHS_COMMENT = /<!--cw-colwidths:([\d,]+)-->/
  # A markdown table cell is a single line, so the article editor writes a list inside it as these bare tags.
  CELL_LIST_TAG = %r{\A</?(?:ul|ol|li)>\z}

  # When followed_hosts is given, links to any other host get rel="nofollow ugc".
  # With isolate_numbers, phone numbers and dates keep their reading order in RTL text.
  def initialize(followed_hosts: nil, isolate_numbers: false)
    super()
    @followed_hosts = followed_hosts
    @isolate_numbers = isolate_numbers
  end

  # The article editor serializes column widths as a `<!--cw-colwidths:...-->` HTML
  # comment immediately before each resized table. Capture it (emitting nothing) so the
  # next `table` can size itself; any other raw HTML keeps its default rendering.
  def html(node)
    match = node.string_content.match(COLWIDTHS_COMMENT)
    return super unless match

    @pending_colwidths = match[1].split(',').map(&:to_i)
  end

  def inline_html(node)
    return super unless node.parent.type == :table_cell && CELL_LIST_TAG.match?(node.string_content)

    out(node.string_content)
  end

  def table(node)
    widths = @pending_colwidths
    @pending_colwidths = nil

    if sized_widths?(widths)
      out(table_wrapper_open(widths))
      out(inject_table_sizing(capture_html { super(node) }, widths))
    else
      out('<div class="tableWrapper">')
      super
    end
    out('</div>')
  end

  def text(node)
    content = node.string_content

    html = content.include?('^') ? parse_sup(content).join : escape_html(content)
    html = html.gsub(BidiText::NUMBER_GROUP) { |number| %(<bdo dir="ltr">#{number}</bdo>) } if @isolate_numbers && !@in_plain
    out(html)
  end

  def link(node)
    return if surrounded_by_empty_lines?(node) && render_embedded_content(node)

    return super unless nofollow?(node.url)

    out('<a href="', sanitized_href(node.url), '" rel="nofollow ugc"')
    out(' title="', escape_html(node.title), '"') if node.title.present?
    out('>', :children, '</a>')
  end

  def image(node)
    src = sanitized_href(portal_image_src(node.url))
    width = extract_image_width(src)
    plain do
      out(%(<img src="#{src}"))
      out(' alt="', :children, '"')
      out(%( title="#{escape_html(node.title)}")) if node.title.present?
      out(%( style="width: #{width}; max-width: 100%; height: auto;")) if width
      out(' />')
    end
  end

  private

  def nofollow?(url)
    return false if @followed_hosts.nil?

    host = URI.parse(url).host
    host.present? && @followed_hosts.exclude?(host)
  rescue URI::InvalidURIError
    true
  end

  def sized_widths?(widths)
    widths.is_a?(Array) && widths.any? { |w| w.to_i.positive? }
  end

  def fully_sized?(widths)
    widths.all? { |w| w.to_i.positive? }
  end

  # Fully-sized tables hug their exact width so the card doesn't trail empty space;
  # partial tables stay a plain full-width card so flexible columns can expand.
  def table_wrapper_open(widths)
    return '<div class="tableWrapper">' unless fully_sized?(widths)

    %(<div class="tableWrapper" style="width: #{total_width(widths)}px; max-width: 100%;">)
  end

  # Let the gem render the whole table, then splice a <colgroup> and sizing style
  # into the opening <table> tag. Delegating the row/cell/tbody/alignment markup to
  # super keeps this working across commonmarker upgrades.
  # `!important` overrides the portal's `[&_table]:!min-w-full` Tailwind rule.
  def inject_table_sizing(html, widths)
    opening = %(<table style="#{table_sizing_style(widths)}">\n#{colgroup_html(widths)})
    html.sub(/<table[^>]*>\n?/, opening)
  end

  # Capture everything `super` writes by swapping the renderer's output buffer.
  def capture_html
    original = @stream
    @stream = StringIO.new(+'')
    yield
    @stream.string
  ensure
    @stream = original
  end

  # Total table width: each column's saved width, or the cell min for unsized ones.
  def total_width(widths)
    widths.sum { |w| w.to_i.positive? ? w.to_i : TABLE_CELL_MIN_WIDTH_PX }
  end

  # Fully sized → lock to the exact total (min-width too, so a narrow saved width
  # beats the portal's `[&_table]:!min-w-full`). Partial → `max(100%, total)` fills
  # the container (flexible columns) yet scrolls when the sized columns exceed it.
  def table_sizing_style(widths)
    total = total_width(widths)
    return "table-layout: fixed; min-width: max(100%, #{total}px) !important;" unless fully_sized?(widths)

    "table-layout: fixed; width: #{total}px !important; min-width: #{total}px !important;"
  end

  def colgroup_html(widths)
    cols = widths.map { |w| w.to_i.positive? ? %(<col style="width: #{w.to_i}px;">) : '<col>' }
    "<colgroup>#{cols.join}</colgroup>\n"
  end

  def extract_image_width(src)
    extract_px_param(src, 'cw_image_width')
  end

  def query_param(src, key)
    query = URI.parse(src).query
    query && CGI.parse(query)[key]&.first
  rescue URI::InvalidURIError
    nil
  end

  def extract_px_param(src, key)
    return unless query_param(src, key) =~ /\A(\d+)px\z/

    px = Regexp.last_match(1).to_i
    "#{px}px" if px.between?(1, 2000)
  end

  def surrounded_by_empty_lines?(node)
    prev_node_empty?(node.previous) && next_node_empty?(node.next)
  end

  def prev_node_empty?(prev_node)
    prev_node.nil? || node_empty?(prev_node)
  end

  def next_node_empty?(next_node)
    next_node.nil? || node_empty?(next_node)
  end

  def node_empty?(node)
    (node.type == :text && node.string_content.strip.empty?) || (node.type != :text)
  end

  def render_embedded_content(node)
    link_url = node.url
    embed_html = find_matching_embed(link_url)

    return false unless embed_html

    out(apply_embed_width(embed_html, link_url))
    true
  end

  # The editor stores a resized embed's width (cw_video_width) on the link.
  # Percentage padding (aspect-ratio boxes) resolves against the containing
  # block, so the saved width goes on a wrapper and the root fills it.
  def apply_embed_width(html, link_url)
    width = extract_px_param(link_url, 'cw_video_width')
    return html unless width

    fragment = Nokogiri::HTML5.fragment(html)
    root = fragment.elements.first
    root['style'] = [root['style'], 'width: 100%; height: auto;'].compact.join(' ')
    %(<div style="width: #{width}; max-width: 100%;">#{fragment.to_html}</div>)
  end

  def find_matching_embed(link_url)
    self.class.embed_regexes.each do |embed_key, regex|
      match = link_url.match(regex)
      next unless match

      return render_embed_from_match(embed_key, match)
    end

    nil
  end

  def render_embed_from_match(embed_key, match_data)
    embed_config = self.class.config[embed_key]
    return nil unless embed_config

    # Use gsub (not format) so CSS `%` values in templates don't need escaping.
    # Captured values are HTML-escaped since they land inside HTML attribute contexts.
    replacements = match_data.named_captures.to_h { |var_name, value| ["%{#{var_name}}", CGI.escapeHTML(value)] }
    embed_config['template'].gsub(Regexp.union(replacements.keys), replacements)
  end

  def parse_sup(content)
    content.split(/(\^[^\^]+\^)/).map do |segment|
      if segment.start_with?('^') && segment.end_with?('^')
        "<sup>#{escape_html(segment[1..-2])}</sup>"
      else
        escape_html(segment)
      end
    end
  end
end
