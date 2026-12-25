module MarkdownCodeBlockRenderer
  # CommonMarker's Ruby renderer writes the fence language into the class attribute without escaping it.
  def code_block(node)
    language = node.fence_info.to_s.split.first
    language_class = %( class="language-#{escape_html(language)}") if language

    block do
      out("<pre><code#{language_class}>", escape_html(node.string_content), '</code></pre>')
    end
  end
end
