class Instagram::CommentText < Instagram::WebhooksBaseService
  class AuthorMissingError < StandardError; end

  attr_reader :comment

  def initialize(comment, channel)
    @comment = comment.with_indifferent_access
    super(channel)
  end

  def perform
    inbox_channel(@channel.instagram_id)
    return if @inbox.blank?

    if @inbox.channel.reauthorization_required?
      Rails.logger.info("Skipping comment; reauthorization required for inbox #{@inbox.id}")
      return
    end

    ensure_commenter!

    return report_missing_commenter if commenter_id.blank?

    # Ignore comments authored by the connected account itself (our own replies / echoes)
    # to avoid feedback loops.
    return if own_comment?

    find_or_create_contact(commenter_user)
    return if @contact_inbox.blank?

    Messages::Instagram::CommentBuilder.new(@comment, @inbox).perform
  end

  private

  def own_comment?
    commenter_id == @channel.instagram_id.to_s
  end

  def commenter_id
    @comment.dig(:from, :id).to_s
  end

  # Meta documents `from.id` (Instagram-scoped ID) on comment notifications. If a payload
  # arrives without it, read the author from the comment itself instead of dropping the
  # event or keying the contact on a mutable username.
  # ref: https://developers.facebook.com/docs/instagram-platform/instagram-graph-api/reference/ig-comment
  def ensure_commenter!
    return if @comment.dig(:from, :id).present? || @comment[:id].blank?

    author = fetch_comment_author
    @comment[:from] = author.with_indifferent_access if author.is_a?(Hash) && author['id'].present?
  end

  def fetch_comment_author
    response = HTTParty.get("#{@channel.base_uri}/#{@comment[:id]}",
                            query: { fields: 'from', access_token: @channel.access_token }, timeout: 10)
    parsed = response.parsed_response
    parsed['from'] if response.success? && parsed.is_a?(Hash)
  rescue StandardError => e
    Rails.logger.warn("Instagram comment author lookup failed: #{e.class} : inbox #{@inbox&.id}")
    nil
  end

  def report_missing_commenter
    error = AuthorMissingError.new("Instagram comment without author id : inbox #{@inbox.id}")
    ChatwootExceptionTracker.new(error, account: @inbox.account).capture_exception
  end

  # Build the user hash expected by WebhooksBaseService#find_or_create_contact.
  # The comments webhook already provides the commenter's username, so a Graph API
  # profile fetch is not required for the base flow.
  def commenter_user
    {
      'id' => commenter_id,
      'name' => @comment.dig(:from, :username).presence || fallback_contact_name(commenter_id),
      'username' => @comment.dig(:from, :username)
    }.with_indifferent_access
  end
end
