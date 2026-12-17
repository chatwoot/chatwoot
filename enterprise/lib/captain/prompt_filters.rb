module Captain::PromptFilters
  def attribute_text(input, limit)
    input.to_s.gsub(/[[:space:][:cntrl:]]+/, ' ').gsub(/\p{Pd}{3,}/, '-').strip.truncate(limit.to_i)
  end
end
