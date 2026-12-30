module BidiHelper
  RTL_LANGUAGES = %w[ar dv fa he ku ps sd ug ur yi].freeze
  # Splitting with a capture group keeps the numbers, at the odd positions.
  NUMBER_PARTS = /(#{BidiText::NUMBER_GROUP})/

  def html_dir_attribute(locale)
    RTL_LANGUAGES.include?(locale.to_s.split(/[_-]/).first) ? 'rtl' : 'ltr'
  end

  # Titles and descriptions can be in another language than the page around them.
  def text_direction(text)
    BidiText.direction(text) || 'auto'
  end

  # An element in the direction of its own text, e.g. bidi_tag(:h3, article.title, class: 'text-lg').
  def bidi_tag(name, text, **)
    content_tag(name, isolate_numbers(text), dir: text_direction(text), **)
  end

  private

  # Phone numbers and dates keep their reading order in RTL text.
  def isolate_numbers(text)
    return text unless BidiText.rtl_text?(text)

    parts = text.split(NUMBER_PARTS, -1)
    safe_join(parts.map.with_index { |part, index| index.odd? ? tag.bdo(part, dir: 'ltr') : part })
  end
end
