class ZaloOa::Client
  # Zalo error codes that retrying cannot fix until the OA owner changes something
  # (upgrade the OA package, re-authorize the app). Anything else is treated as transient.
  PERMANENT_ERROR_CODES = {
    -224 => 'OA tier package does not include this API',
    -216 => 'access token is invalid',
    -124 => 'access token is invalid or expired'
  }.freeze

  class Error < StandardError
    attr_reader :code

    def initialize(message = nil, code: nil)
      super(message)
      @code = code
    end

    def permanent?
      PERMANENT_ERROR_CODES.key?(code)
    end

    # Agent-facing text for ZBS failures: a hint for known codes, then Zalo's own wording.
    def zbs_description
      hint = I18n.t("errors.zalo_oa.zbs.codes.#{code}", default: '') if code
      [hint.presence, "Zalo #{code}: #{message}".squish].compact.join(' — ')
    end
  end

  OAUTH_BASE = 'https://oauth.zaloapp.com/v4/oa'.freeze
  API_BASE = 'https://openapi.zalo.me'.freeze
  # ZBS Template Message (formerly ZNS) APIs live on their own host but take the same OA access token.
  ZBS_BASE = 'https://business.openapi.zalo.me'.freeze
  ZBS_TEMPLATE_STATUS_ENABLED = 1

  class << self
    def permission_url(app_id:, redirect_uri:, state:)
      query = { app_id: app_id, redirect_uri: redirect_uri, state: state }.to_query
      "#{OAUTH_BASE}/permission?#{query}"
    end

    def exchange_code(app_id:, app_secret:, code:)
      request_token(app_secret, app_id: app_id, grant_type: 'authorization_code', code: code)
    end

    def refresh_token(app_id:, app_secret:, refresh_token:)
      request_token(app_secret, app_id: app_id, grant_type: 'refresh_token', refresh_token: refresh_token)
    end

    def fetch_oa_profile(access_token)
      body = get("#{API_BASE}/v2.0/oa/getoa", access_token)
      oa_id = body.dig('data', 'oa_id')
      raise Error, "getoa failed: #{body['error']} #{body['message']}".strip if oa_id.blank?

      { oa_id: oa_id.to_s, name: body.dig('data', 'name').presence }
    end

    def fetch_user_profile(access_token, user_id)
      body = get("#{API_BASE}/v3.0/oa/user/detail", access_token, data: { user_id: user_id }.to_json)
      data = body['data']
      return nil if data.blank? || data['display_name'].blank?

      {
        name: data['display_name'].to_s,
        avatar_url: data['avatar'].presence,
        phone: data.dig('shared_info', 'phone').presence,
        follower: data['user_is_follower'],
        tags: Array(data.dig('tags_and_notes_info', 'tag_names')),
        # dd/mm/yyyy
        last_interaction_date: data['user_last_interaction_date'].presence
      }
    end

    # GMF group chats (verified OA on the Advanced or Premium package).
    def group_info(access_token, group_id)
      get("#{API_BASE}/v3.0/oa/group/getgroup", access_token, group_id: group_id).dig('data', 'group_info')
    end

    def list_groups(access_token, offset:, count:)
      get("#{API_BASE}/v3.0/oa/group/getgroupsofoa", access_token, offset: offset, count: count)['data']
    end

    # GMF packages the OA can attach a new group to; each carries the asset_id create_group needs.
    def group_quota(access_token)
      Array(post_oa('/v3.0/oa/quota/group', access_token, quota_owner: 'OA'))
    end

    # member_user_ids must be 1-99 users, at least one of them an admin of the OA.
    def create_group(access_token, name:, description:, asset_id:, member_user_ids:)
      body = { group_name: name, group_description: description.presence, asset_id: asset_id, member_user_ids: member_user_ids }.compact
      post_oa('/v3.0/oa/group/creategroupwithoa', access_token, body)
    end

    # Tags the user on the OA; Zalo creates the tag when it does not exist yet.
    def tag_follower(access_token, user_id, tag_name)
      post_oa('/v2.0/oa/tag/tagfollower', access_token, user_id: user_id.to_i, tag_name: tag_name)
    end

    def untag_follower(access_token, user_id, tag_name)
      post_oa('/v2.0/oa/tag/rmfollowerfromtag', access_token, user_id: user_id.to_i, tag_name: tag_name)
    end

    def send_request_user_info(access_token:, user_id:, title:, subtitle:, image_url: nil)
      message = {
        attachment: {
          type: 'template',
          payload: {
            template_type: 'request_user_info',
            elements: [{ title: title, subtitle: subtitle, image_url: image_url }.compact]
          }
        }
      }
      post_message(access_token, user_id, message)
    end

    def list_recent_chats(access_token:, oa_id:, offset:, count:)
      body = get("#{API_BASE}/v2.0/oa/listrecentchat", access_token,
                 data: { offset: offset, count: count }.to_json)
      rows = body['data'].is_a?(Array) ? body['data'] : body.dig('data', 'chats')
      Array(rows).filter_map do |row|
        next unless row.respond_to?(:with_indifferent_access)

        row = row.with_indifferent_access
        from_id = row[:from_id].to_s
        to_id = row[:to_id].to_s
        user_id = from_id.present? && from_id != oa_id.to_s ? from_id : to_id
        user_id.present? ? row.merge(user_id: user_id) : nil
      end
    end

    def conversation_messages(access_token:, user_id:, offset:, count:)
      body = get("#{API_BASE}/v2.0/oa/conversation", access_token,
                 data: { user_id: user_id, offset: offset, count: count }.to_json)
      rows = body['data'].is_a?(Array) ? body['data'] : body.dig('data', 'messages')
      Array(rows).filter_map { |row| row.with_indifferent_access if row.respond_to?(:with_indifferent_access) }
    end

    def list_zbs_templates(access_token, offset:, limit:)
      body = get("#{ZBS_BASE}/template/all", access_token, offset: offset, limit: limit, status: ZBS_TEMPLATE_STATUS_ENABLED)
      { templates: Array(body['data']), total: body.dig('metadata', 'total').to_i }
    end

    def zbs_template_info(access_token, template_id)
      get("#{ZBS_BASE}/template/info/v2", access_token, template_id: template_id)['data']
    end

    # Returns Zalo's msg_id. tracking_id is required by Zalo and comes back on the delivery webhook.
    def send_zbs_template(access_token, phone:, template_id:, template_data:, tracking_id:)
      Rails.logger.info("[ZBS] POST /message/template template_id=#{template_id} tracking_id=#{tracking_id}")
      body = { phone: phone, template_id: template_id, template_data: template_data, tracking_id: tracking_id }
      post_zbs('/message/template', access_token, body)['msg_id'].to_s
    end

    # Submits a template for Zalo review; returns template_id, status, preview_url and prices.
    def create_zbs_template(access_token, template)
      post_zbs('/template/create', access_token, template)
    end

    # Resubmits a template Zalo rejected (Zalo only allows editing REJECT templates).
    def edit_zbs_template(access_token, template_id, template)
      post_zbs('/template/edit', access_token, template.merge(template_id: template_id))
    end

    # Uploads a logo (PNG 400x96) or image (16:9) for a template, at most 500 KB; returns its media_id.
    def upload_zbs_image(access_token, file)
      response = HTTParty.post("#{ZBS_BASE}/upload/image", headers: { 'access_token' => access_token }, body: { file: file })
      zbs_data(response)['media_id'].to_s
    end

    # Agents and branches of the OA's call center (Zalo Cloud Connect or Mini Call Center).
    def call_center_info(access_token)
      get("#{API_BASE}/v3.0/oa/call/getmccinfo", access_token)['data'] || {}
    end

    # A link and QR code customers open to call the OA; Zalo returns how many seconds they stay valid in `ttl`.
    def inbound_call_link(access_token, call_type:, branch_id: nil)
      post_oa('/v3.0/oa/call/inbound', access_token, { call_type: call_type, branch_id: branch_id.presence }.compact)
    end

    private

    def post_oa(path, access_token, body)
      response = HTTParty.post(
        "#{API_BASE}#{path}",
        headers: { 'access_token' => access_token, 'Content-Type' => 'application/json' },
        body: body.to_json
      )
      zbs_data(response)
    end

    def post_zbs(path, access_token, body)
      response = HTTParty.post(
        "#{ZBS_BASE}#{path}",
        headers: { 'access_token' => access_token, 'Content-Type' => 'application/json' },
        body: body.to_json
      )
      zbs_data(response)
    end

    def zbs_data(response)
      body = response.parsed_response
      raise Error, "HTTP #{response.code}" unless body.is_a?(Hash)
      raise Error.new(body['message'], code: body['error'].to_i) unless body['error'].to_i.zero?

      body['data'] || {}
    end

    # The app secret travels in a `secret_key` header, not the form body.
    def request_token(app_secret, fields)
      response = HTTParty.post(
        "#{OAUTH_BASE}/access_token",
        headers: { 'secret_key' => app_secret, 'Content-Type' => 'application/x-www-form-urlencoded' },
        body: URI.encode_www_form(fields)
      )
      body = response.parsed_response
      raise Error, "token request failed: #{body.try(:[], 'error')} #{body.try(:[], 'message')}".strip if body.try(:[], 'access_token').blank?

      {
        access_token: body['access_token'],
        refresh_token: body['refresh_token'],
        expires_in: body.fetch('expires_in', 3600).to_i
      }
    end

    def get(url, access_token, query = {})
      response = HTTParty.get(url, headers: { 'access_token' => access_token }, query: query)
      raise Error, "request to #{url} failed with status #{response.code}" unless response.success?

      body = response.parsed_response
      if body.is_a?(Hash) && body['error'].to_i != 0
        raise Error.new("request to #{url} failed: #{body['error']} #{body['message']}", code: body['error'].to_i)
      end

      body
    end

    def post_message(access_token, user_id, message)
      response = HTTParty.post(
        "#{API_BASE}/v3.0/oa/message/cs",
        headers: { 'access_token' => access_token, 'Content-Type' => 'application/json' },
        body: { recipient: { user_id: user_id }, message: message }.to_json
      )
      body = response.parsed_response
      unless response.success? && body.is_a?(Hash) && body['error'].to_i.zero?
        raise Error, "request user info failed: #{body.try(:[], 'error')} #{body.try(:[], 'message')}".strip
      end

      body
    end
  end
end
