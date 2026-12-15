class Captain::Tools::GetCannedResponsesService < RubyLLM::Tool
  prepend Captain::Tools::Instrumentation

  MAX_CALLS = 3
  MAX_NAMES = 3
  NAME_LENGTH = (1..255)
  INDEX_ENTRY_LIMIT = 150
  INDEX_PREVIEW_LENGTH = 80

  description 'Read the full text of saved replies, by their names from the saved reply list'
  parameters type: 'object', required: %w[names], additionalProperties: false,
             properties: {
               names: { type: 'array', items: { type: 'string' }, minItems: 1, maxItems: MAX_NAMES,
                        description: 'Names of the saved replies to read, exactly as listed' }
             }

  def self.index_for(account, user:)
    canned_responses = account.canned_responses.visible_to(user).order(updated_at: :desc).limit(INDEX_ENTRY_LIMIT + 1).to_a
    if canned_responses.size > INDEX_ENTRY_LIMIT
      Rails.logger.info("[CAPTAIN][GetCannedResponses] account=#{account.id} more than #{INDEX_ENTRY_LIMIT} canned responses, newest listed")
    end
    canned_responses.first(INDEX_ENTRY_LIMIT).map { |canned_response| index_line(canned_response) }.join("\n").presence
  end

  def self.index_line(canned_response)
    preview = canned_response.content.to_s.squish.truncate(INDEX_PREVIEW_LENGTH)
    "- #{canned_response.short_code}: #{preview}"
  end

  def initialize(account:, user:)
    @account = account
    @user = user
    @calls = 0
    super()
  end

  def name
    'get_canned_responses'
  end

  def execute(names: nil, **)
    requested = requested_names(names)
    return 'Give a list of one to three saved reply names.' if requested.nil?
    return 'The limit for reading saved replies in this draft has been reached.' if @calls >= MAX_CALLS

    @calls += 1
    found = matching_canned_responses(requested)
    log_call(requested.size, found.size)
    requested.map { |name| format_entry(name, best_match(found, name)) }.join
  end

  private

  def requested_names(names)
    return unless names.is_a?(Array) && names.any? && names.all?(String)

    cleaned = names.uniq.first(MAX_NAMES)
    cleaned if cleaned.all? { |name| name.strip.present? && NAME_LENGTH.cover?(name.length) }
  end

  def matching_canned_responses(requested)
    lookups = requested.flat_map { |name| trimmed_candidates(name) }.map(&:downcase).uniq
    trimmed_short_code = Arel::Nodes::NamedFunction.new('btrim', [CannedResponse.arel_table[:short_code].lower])
    @account.canned_responses.visible_to(@user).where(trimmed_short_code.in(lookups)).to_a
  end

  def best_match(found, name)
    raw = [name, name.delete_prefix('/')].uniq
    trimmed = trimmed_candidates(name)

    find_by_candidate(found, raw) { |cr, candidate| cr.short_code == candidate } ||
      find_by_candidate(found, trimmed) { |cr, candidate| cr.short_code.strip == candidate } ||
      find_by_candidate(found, raw) { |cr, candidate| cr.short_code.casecmp?(candidate) } ||
      find_by_candidate(found, trimmed) { |cr, candidate| cr.short_code.strip.casecmp?(candidate) }
  end

  def trimmed_candidates(name)
    stripped = name.strip
    [stripped, stripped.delete_prefix('/').strip].uniq
  end

  def find_by_candidate(found, candidates)
    candidates.each do |candidate|
      match = found.find { |canned_response| yield(canned_response, candidate) }
      return match if match
    end
    nil
  end

  def format_entry(name, canned_response)
    return "\nNo saved reply named #{name}.\n" unless canned_response

    "\n<saved_reply name=\"#{ERB::Util.html_escape(canned_response.short_code)}\">\n#{canned_response.content}\n</saved_reply>\n"
  end

  def log_call(requested_count, found_count)
    Rails.logger.info("[CAPTAIN][GetCannedResponses] account=#{@account.id} call=#{@calls} requested=#{requested_count} found=#{found_count}")
  end
end
