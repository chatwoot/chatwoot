require 'open3'
require 'tempfile'

class Api::V1::Accounts::PhoneCallsController < Api::V1::Accounts::BaseController
  include ActionController::Live

  class RecordingTranscodeError < StandardError; end

  skip_before_action :authenticate_user!, :current_account, if: :signed_recording_request?
  before_action :phone_call, only: %i[show recording emotion_analysis emotion_report update_emotion_report]

  # The dashboard calls Chatwoot, never the PBX. Chatwoot authorizes the agent
  # then proxies an authenticated request to the recording provider.
  def show
    report = @phone_call.metadata['callbot_report']
    return head :not_found unless report.is_a?(Hash)

    render json: callbot_details(report)
  end

  def emotion_reports
    phone_calls = PhoneCall.where(account: Current.account, conversation: permitted_conversations).left_joins(:emotion_report)
    phone_calls = phone_calls.where(phone_calls: { status: params[:call_status] }) if params[:call_status].present?
    phone_calls = phone_calls.where(phone_calls: { direction: params[:direction] }) if params[:direction].present?
    if params[:status] == 'not_analyzed'
      phone_calls = phone_calls.where(phone_call_emotion_reports: { id: nil })
    elsif params[:status].present?
      phone_calls = phone_calls.where(phone_call_emotion_reports: { status: params[:status] })
    end
    if params[:emotion].present?
      phone_calls = phone_calls.where(phone_call_emotion_reports: { emotion: emotion_filter_values })
    end
    if params[:action_status].present?
      phone_calls = phone_calls.where(phone_call_emotion_reports: { action_status: params[:action_status] })
    end
    phone_calls = phone_calls.where(phone_call_emotion_reports: { purpose: params[:purpose] }) if params[:purpose].present?

    total = phone_calls.count
    page = [params.fetch(:page, 1).to_i, 1].max
    limit = params.fetch(:limit, 50).to_i.clamp(1, 100)
    phone_calls = phone_calls.includes(:conversation, emotion_report: :conversation)
                             .order(Arel.sql('COALESCE(phone_calls.started_at, phone_calls.created_at) DESC'))
                             .offset((page - 1) * limit)
                             .limit(limit)

    render json: {
      data: phone_calls.map { |call| phone_call_report_data(call) },
      counts: emotion_report_counts,
      meta: {
        current_page: page,
        per_page: limit,
        total_entries: total,
        total_pages: (total.to_f / limit).ceil
      }
    }
  end

  def emotion_report
    render json: @phone_call.emotion_report&.report_data || { status: 'pending', phone_call_id: @phone_call.id }
  end

  def update_emotion_report
    report = @phone_call.emotion_report
    return head :not_found unless report

    report.update!(params.require(:emotion_report).permit(:action_status, :purpose))
    render json: report.report_data
  end

  def recording
    return render_playback_url if playback_url_request? && !signed_recording_request?
    return proxy_pbx_recording if @phone_call.metadata['pbx_recording_url'].present?
    return proxy_callytics_recording if @phone_call.metadata['callytics_recording_resource'].present?

    head :not_found
  end

  def emotion_analysis
    raise Pundit::NotAuthorizedError unless Current.account.feature_enabled?('call_emotion_analysis')

    result = Phone::CallEmotionAnalysisService.new(@phone_call).perform
    @phone_call.update!(metadata: @phone_call.metadata.merge('emotion_analysis' => result))
    report = PhoneCallEmotionReport.create_or_find_by!(phone_call_id: @phone_call.id) do |record|
      record.assign_attributes(
        account: @phone_call.account,
        conversation: @phone_call.conversation,
        inbox: @phone_call.inbox,
        purpose: 'monitoring',
        action_status: 'none'
      )
    end
    report.update!(
      status: 'completed',
      emotion: result['emotion'],
      reason: result.dig('semantic_emotion', 'reason'),
      transcript: result['transcript'],
      asr_model: result['asr_model'],
      asr_provider: result['asr_provider'],
      asr_runtime: result['asr_runtime'],
      llm_model: result['llm_model'],
      llm_provider: result['llm_provider'],
      processed_at: Time.current,
      error_message: nil
    )
    normalized_result = result.merge(
      'emotion' => report.emotion,
      'semantic_emotion' => result.fetch('semantic_emotion', {}).merge('label' => report.emotion),
      'report_id' => report.id,
      'emotion_tag' => report.emotion_tag
    )
    @phone_call.update!(metadata: @phone_call.metadata.merge('emotion_analysis' => normalized_result))
    message = @phone_call.message
    if message
      message.update!(content_attributes: { data: @phone_call.message_data })
      message.reload.send_update_event
    end
    render json: normalized_result
  rescue CustomExceptions::Llm::FeatureNotConfigured => e
    render json: { error: e.message }, status: :unprocessable_entity
  rescue Phone::PbxRecordingFetcher::RecordingUnavailable,
         Phone::OpenrouterTranscriptionService::TranscriptionFailed,
         Phone::JevEmotionAnalysisService::DecisionFailed => e
    Rails.logger.warn("Phone emotion analysis failed for phone_call=#{@phone_call.id}: #{e.message}")
    render json: { error: e.message }, status: :bad_gateway
  rescue StandardError => e
    Rails.logger.error("Phone emotion analysis failed for phone_call=#{@phone_call.id}: #{e.class}: #{e.message}")
    render json: { error: 'Call emotion analysis failed' }, status: :unprocessable_entity
  end

  private

  def emotion_filter_values
    PhoneCallEmotionReport.emotion_filter_values(params[:emotion])
  end

  def emotion_report_counts
    calls = PhoneCall.where(account: Current.account, conversation: permitted_conversations)
    {
      total: calls.count,
      call_status: calls.group(:status).count,
      direction: calls.group(:direction).count,
      emotion: normalized_emotion_counts,
      report_status: permitted_emotion_reports.group(:status).count,
      action_status: permitted_emotion_reports.group(:action_status).count
    }
  end

  def normalized_emotion_counts
    raw_counts = permitted_emotion_reports.group(:emotion).count
    raw_counts.each_with_object(Hash.new(0)) do |(emotion, count), normalized|
      next if emotion.blank?

      normalized[PhoneCallEmotionReport.normalize_emotion_label(emotion)] += count
    end
  end

  # Matches ConversationEmotionReportsController#permitted_reports: an agent with
  # no inbox membership must not see (or be able to infer, via counts) call data
  # for conversations they aren't authorized to view.
  def permitted_conversations
    @permitted_conversations ||= Conversations::PermissionFilterService.new(Current.account.conversations, Current.user, Current.account).perform
  end

  def permitted_emotion_reports
    PhoneCallEmotionReport.where(account: Current.account, conversation: permitted_conversations)
  end

  def phone_call_report_data(phone_call)
    return phone_call.emotion_report.report_data if phone_call.emotion_report

    {
      phone_call_id: phone_call.id,
      account_id: phone_call.account_id,
      conversation_id: phone_call.conversation&.display_id,
      conversation_record_id: phone_call.conversation_id,
      message_id: phone_call.message_id,
      inbox_id: phone_call.inbox_id,
      direction: phone_call.direction,
      customer_number: phone_call.customer_number,
      extension: phone_call.extension,
      call_status: phone_call.status,
      duration_seconds: phone_call.duration_seconds,
      status: 'not_analyzed',
      started_at: phone_call.started_at&.iso8601,
      ended_at: phone_call.ended_at&.iso8601,
      created_at: phone_call.created_at&.iso8601
    }.compact
  end

  def phone_call
    if signed_recording_request?
      payload = recording_token_verifier.verified(params[:token])&.with_indifferent_access
      return head :unauthorized unless payload

      @phone_call = PhoneCall.find_by(id: payload[:phone_call_id], account_id: payload[:account_id])
      return head :not_found unless @phone_call && @phone_call.id.to_s == params[:id] && @phone_call.account_id.to_s == params[:account_id]

      return
    end

    @phone_call = PhoneCall.where(account: Current.account).find(params[:id])
    authorize @phone_call.conversation, :show?
  end

  def render_playback_url
    token = recording_token_verifier.generate(
      { phone_call_id: @phone_call.id, account_id: @phone_call.account_id },
      expires_in: 1.hour
    )
    render json: {
      url: url_for(action: :recording, account_id: @phone_call.account_id, id: @phone_call.id, token: token, only_path: true)
    }
  end

  def signed_recording_request?
    action_name == 'recording' && params[:token].present?
  end

  def playback_url_request?
    ActiveModel::Type::Boolean.new.cast(params[:playback_url])
  end

  def recording_token_verifier
    Rails.application.message_verifier('phone_call_recording')
  end

  def callbot_details(report)
    result = report['result'].is_a?(Hash) ? report['result'] : {}
    conversation = report['conversation'].is_a?(Hash) ? report['conversation'] : {}

    {
      id: @phone_call.id,
      call_id: @phone_call.linked_id,
      campaign_id: report['campaign_id'],
      direction: @phone_call.direction,
      status: @phone_call.status,
      customer_number: @phone_call.customer_number,
      from_number: @phone_call.from_number,
      to_number: @phone_call.to_number,
      duration_seconds: @phone_call.duration_seconds,
      hangup_cause: @phone_call.hangup_cause,
      started_at: @phone_call.started_at&.iso8601,
      answered_at: @phone_call.answered_at&.iso8601,
      ended_at: @phone_call.ended_at&.iso8601,
      outcome: result['outcome'],
      summary: result['summary'],
      analysis_status: result['analysisStatus'],
      customer_intent: result['customerIntent'],
      customer_disposition: result['customerDisposition'],
      callback_status: result.dig('callback', 'status'),
      business_resolution: result.dig('business', 'resolution'),
      failure_reason: result.dig('business', 'failureReason'),
      captured_fields: result.dig('captured', 'fields') || {},
      confirmed_actions: result.dig('captured', 'confirmedActions') || [],
      actions: result['actions'].is_a?(Array) ? result['actions'] : [],
      metadata: report['metadata'].is_a?(Hash) ? report['metadata'] : {},
      transcript: callbot_transcript(conversation['turns'])
    }.compact
  end

  def callbot_transcript(turns)
    return [] unless turns.is_a?(Array)

    turns.filter_map do |turn|
      next unless turn.is_a?(Hash) && turn['text'].present?

      {
        speaker: turn['speaker'],
        text: turn['text'].gsub(/\s*\|(?:CHAT|ENDCALL)<\/ctl>\s*/i, '').strip,
        occurred_at: turn['occurredAt']
      }.compact
    end
  end

  def proxy_pbx_recording
    source_url = @phone_call.metadata['pbx_recording_url']
    return head :not_found unless recording_secret.present?

    uri = URI.parse(source_url)
    return head :bad_gateway unless uri.is_a?(URI::HTTPS)

    request_to_pbx = Net::HTTP::Get.new(uri)
    request_to_pbx['Range'] = request.headers['Range'] if request.headers['Range'].present?
    timestamp = Time.current.utc.iso8601
    nonce = SecureRandom.hex(16)
    request_to_pbx['X-Chatwoot-Timestamp'] = timestamp
    request_to_pbx['X-Chatwoot-Nonce'] = nonce
    request_to_pbx['X-Chatwoot-Signature'] = recording_signature(timestamp, nonce, request_to_pbx.method, uri.request_uri)

    stream_response(uri, request_to_pbx)
  rescue URI::InvalidURIError
    head :bad_gateway
  end

  # Callytics sends a relative vendor API resource, never a public object URL.
  # Keep its API key on the server and only allow the documented recording path.
  def proxy_callytics_recording
    return head :not_found unless callytics_api_key.present?

    resource = @phone_call.metadata['callytics_recording_resource'].to_s
    return head :not_found unless resource.match?(%r{\A/api/v1/vendor/call-reports/[^/]+/recording\z})

    uri = URI.join(callytics_api_base_url, resource)
    return head :bad_gateway unless uri.is_a?(URI::HTTPS)

    request_to_callytics = Net::HTTP::Get.new(uri)
    request_to_callytics['X-Callytics-API-Key'] = callytics_api_key

    send_callytics_response(uri, request_to_callytics)
  rescue URI::InvalidURIError
    head :bad_gateway
  end

  # Callytics currently returns Ogg/Opus. Safari and iOS support varies, so
  # normalize it to MP3 before returning it to the authenticated dashboard.
  # Buffering also prevents a browser-aborted media probe from breaking the
  # upstream ActionController::Live stream halfway through.
  def send_callytics_response(uri, outbound_request)
    return send_cached_recording if @phone_call.cached_recording.attached?

    upstream = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 60) do |http|
      http.request(outbound_request)
    end

    body, content_type = compatible_recording(upstream.body, upstream['Content-Type'])
    if upstream.is_a?(Net::HTTPSuccess) && content_type == 'audio/mpeg'
      cache_recording(body, content_type)
      return send_cached_recording
    end

    response.headers['Cache-Control'] = 'private, no-store'
    send_data body,
              type: content_type,
              disposition: 'inline',
              status: upstream.code.to_i
  rescue SocketError, Net::OpenTimeout, Net::ReadTimeout, RecordingTranscodeError
    head :bad_gateway
  end

  def send_cached_recording
    blob = @phone_call.cached_recording.blob
    byte_range = requested_byte_range(blob.byte_size)

    return range_not_satisfiable(blob.byte_size) if byte_range == :invalid

    response.headers['Cache-Control'] = 'private, no-store'
    response.headers['Accept-Ranges'] = 'bytes'

    if byte_range
      body = blob.download_chunk(byte_range)
      response.headers['Content-Range'] = "bytes #{byte_range.begin}-#{byte_range.end}/#{blob.byte_size}"
      send_data body,
                type: blob.content_type,
                disposition: 'inline',
                status: :partial_content
    else
      send_data blob.download,
                type: blob.content_type,
                disposition: 'inline'
    end
  end

  def requested_byte_range(byte_size)
    range_header = request.headers['Range']
    return if range_header.blank?

    match = range_header.match(/\Abytes=(\d*)-(\d*)\z/)
    return :invalid unless match && (match[1].present? || match[2].present?)

    if match[1].blank?
      suffix_length = match[2].to_i
      return :invalid unless suffix_length.positive?

      return [byte_size - suffix_length, 0].max..(byte_size - 1)
    end

    range_start = match[1].to_i
    return :invalid if range_start >= byte_size

    range_end = match[2].present? ? [match[2].to_i, byte_size - 1].min : byte_size - 1
    return :invalid if range_end < range_start

    range_start..range_end
  end

  def range_not_satisfiable(byte_size)
    response.headers['Accept-Ranges'] = 'bytes'
    response.headers['Content-Range'] = "bytes */#{byte_size}"
    head :range_not_satisfiable
  end

  def cache_recording(body, content_type)
    @phone_call.cached_recording.attach(
      io: StringIO.new(body),
      filename: "phone-call-#{@phone_call.id}.mp3",
      content_type: content_type
    )
  end

  def compatible_recording(body, content_type)
    return [body, content_type.presence || 'application/octet-stream'] unless content_type.to_s.start_with?('audio/ogg')

    output = Tempfile.create(['phone-call-recording', '.mp3']) do |output_file|
      output_file.close
      _stdout, _error, status = Open3.capture3(
        'ffmpeg', '-y', '-nostdin', '-hide_banner', '-loglevel', 'error',
        '-i', 'pipe:0', '-vn', '-codec:a', 'libmp3lame', '-f', 'mp3', output_file.path,
        stdin_data: body, binmode: true
      )
      raise RecordingTranscodeError unless status.success? && File.size?(output_file.path)

      File.binread(output_file.path)
    end

    [output, 'audio/mpeg']
  end

  def stream_response(uri, outbound_request)
    Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 60) do |http|
      http.request(outbound_request) do |recording_response|
        self.status = recording_response.code.to_i
        response.headers['Content-Type'] = recording_response['Content-Type'].presence || 'audio/wav'
        response.headers['Accept-Ranges'] = recording_response['Accept-Ranges'] || 'bytes'
        response.headers['Content-Range'] = recording_response['Content-Range'] if recording_response['Content-Range'].present?
        response.headers['Content-Length'] = recording_response['Content-Length'] if recording_response['Content-Length'].present?
        response.headers['Cache-Control'] = 'private, no-store'
        recording_response.read_body { |chunk| response.stream.write(chunk) }
      end
    end
  rescue SocketError, Net::OpenTimeout, Net::ReadTimeout
    head :bad_gateway
  ensure
    response.stream.close
  end

  def recording_secret
    ENV.fetch('PBX_RECORDING_FETCH_SECRET', nil)
  end

  def callytics_api_key
    ENV.fetch('CALLYTICS_API_KEY', nil)
  end

  def callytics_api_base_url
    ENV.fetch('CALLYTICS_API_BASE_URL', 'https://api.app.voxa.vn')
  end

  def recording_signature(timestamp, nonce, method, request_uri)
    payload = [timestamp, nonce, method, request_uri].join('.')
    "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', recording_secret, payload)}"
  end
end
