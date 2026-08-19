require "json"
require "net/http"
require "uri"

class ClaudeVideoAnalyzer
  API_URL = URI("https://api.anthropic.com/v1/messages")
  MODELS_URL = URI("https://api.anthropic.com/v1/models?limit=50")
  DEFAULT_MODEL = "claude-sonnet-4-6"
  FALLBACK_MODELS = %w[
    claude-sonnet-4-6
    claude-sonnet-5
    claude-haiku-4-5-20251001
    claude-opus-4-6
  ].freeze
  API_VERSION = "2023-06-01"
  TIMEOUT_SECONDS = 120

  class ConfigurationError < StandardError; end
  class ApiError < StandardError; end

  def self.enabled?
    ENV["ANTHROPIC_API_KEY"].to_s.strip.present?
  end

  def initialize(step_frames:, duration:, user_prompt: nil, full_transcript: nil)
    @step_frames = step_frames
    @duration = duration
    @user_prompt = user_prompt.to_s.strip.presence
    @full_transcript = full_transcript.to_s.strip.presence
  end

  def call
    raise ConfigurationError, "ANTHROPIC_API_KEY が設定されていません" unless self.class.enabled?

    response_body = request_analysis
    parse_response(response_body)
  end

  private

  def request_analysis
    last_error = nil

    candidate_models.each do |model|
      response = perform_request(model)
      return response.body if response.is_a?(Net::HTTPSuccess)

      last_error = parse_api_error(response)
      next if response.code.to_i == 404

      raise ApiError, sanitize_error_message(last_error)
    end

    raise ApiError, sanitize_error_message(last_error || "Claude API error")
  end

  def perform_request(model)
    http = Net::HTTP.new(API_URL.host, API_URL.port)
    http.use_ssl = true
    http.open_timeout = 15
    http.read_timeout = TIMEOUT_SECONDS

    request = Net::HTTP::Post.new(API_URL)
    request["content-type"] = "application/json"
    request["x-api-key"] = api_key
    request["anthropic-version"] = API_VERSION
    request.body = JSON.generate(build_payload(model))

    http.request(request)
  end

  def candidate_models
    configured = ENV["ANTHROPIC_MODEL"].to_s.strip
    ( [configured] + FALLBACK_MODELS + available_models ).compact.uniq.reject(&:empty?)
  end

  def available_models
    @available_models ||= begin
      http = Net::HTTP.new(MODELS_URL.host, MODELS_URL.port)
      http.use_ssl = true
      http.open_timeout = 10
      http.read_timeout = 15

      request = Net::HTTP::Get.new(MODELS_URL)
      request["x-api-key"] = api_key
      request["anthropic-version"] = API_VERSION

      response = http.request(request)
      unless response.is_a?(Net::HTTPSuccess)
        []
      else
        payload = JSON.parse(response.body)
        Array(payload["data"]).map { |model| model["id"] }
      end
    rescue StandardError
      []
    end
  end

  def parse_api_error(response)
    payload = JSON.parse(response.body)
    payload.dig("error", "message") || "Claude API error (#{response.code})"
  rescue JSON::ParserError
    "Claude API error (#{response.code})"
  end

  def build_payload(model)
    {
      model: model,
      max_tokens: 2_000,
      temperature: 0.2,
      system: system_prompt,
      messages: [
        {
          role: "user",
          content: user_content_blocks
        }
      ]
    }
  end

  def system_prompt
    <<~PROMPT.strip
      あなたは業務マニュアル作成の専門家です。
      動画の各ステップには「音声の文字起こし」と「代表フレーム画像」が付与されています。

      最重要ルール:
      - 各ステップのタイトルと説明は、必ずそのステップの「音声の文字起こし」を最優先にしてください。
      - 文字起こしに含まれる発言内容を要約・整理してマニュアル文にしてください。
      - 文字起こしにない作業内容や説明を、画像から推測して追加しないでください。
      - 文字起こしが空の場合のみ、画像を参考にしてください。

      日本語で、現場で使える具体的な手順文にしてください。
      必ず次のJSON形式のみを返してください。説明文やコードブロックは付けないでください。
      {
        "title": "マニュアル全体のタイトル",
        "description": "マニュアル全体の概要（2〜4文）",
        "steps": [
          {
            "position": 1,
            "title": "ステップの短いタイトル",
            "description": "このステップで行う作業の説明（2〜4文）"
          }
        ]
      }
    PROMPT
  end

  def user_content_blocks
    blocks = [
      {
        type: "text",
        text: user_instruction_text
      }
    ]

    @step_frames.each do |frame|
      blocks << {
        type: "text",
        text: step_context_text(frame)
      }
      blocks << {
        type: "image",
        source: {
          type: "base64",
          media_type: "image/jpeg",
          data: frame[:image_base64]
        }
      }
    end

    blocks
  end

  def user_instruction_text
    lines = [
      "動画の長さは約#{@duration.round}秒です。",
      "全#{@step_frames.size}ステップに分割されています。",
      "各ステップには音声文字起こしと代表フレーム画像が付いています。"
    ]
    lines << "ユーザーの作成意図: #{@user_prompt}" if @user_prompt.present?
    lines << "動画全体の文字起こし:\n#{@full_transcript}" if @full_transcript.present?
    lines.join("\n")
  end

  def step_context_text(frame)
    lines = [
      "ステップ #{frame[:position]}（#{format_time(frame[:start_time])} 〜 #{format_time(frame[:end_time])}）"
    ]

    if frame[:transcript].present?
      lines << "音声の文字起こし: #{frame[:transcript]}"
    else
      lines << "音声の文字起こし: （この区間では発話が検出されませんでした）"
    end

    lines.join("\n")
  end

  def parse_response(response_body)
    payload = JSON.parse(response_body)
    text = extract_text(payload)
    json_text = extract_json(text)
    parsed = JSON.parse(json_text)

    {
      title: parsed["title"].to_s.strip,
      description: parsed["description"].to_s.strip,
      steps: normalize_steps(parsed["steps"])
    }
  rescue JSON::ParserError
    raise ApiError, "Claude API の応答を解析できませんでした"
  end

  def extract_text(payload)
    blocks = payload.fetch("content", [])
    text = blocks.filter_map { |block| block["text"] if block["type"] == "text" }.join("\n")
    raise ApiError, "Claude API からテキスト応答がありませんでした" if text.blank?

    text
  end

  def extract_json(text)
    stripped = text.strip
    if stripped.start_with?("```")
      stripped = stripped.gsub(/\A```(?:json)?\s*/i, "").gsub(/\s*```\z/, "")
    end

    start_index = stripped.index("{")
    end_index = stripped.rindex("}")
    raise ApiError, "Claude API の応答に JSON が含まれていませんでした" unless start_index && end_index

    stripped[start_index..end_index]
  end

  def normalize_steps(steps)
    Array(steps).each_with_index.map do |step, index|
      position = step["position"].to_i
      position = index + 1 if position <= 0

      {
        position: position,
        title: step["title"].to_s.strip,
        description: step["description"].to_s.strip
      }
    end.select { |step| step[:title].present? }
  end

  def format_time(seconds)
    minutes = (seconds / 60).floor
    remain = (seconds % 60).floor
    format("%d:%02d", minutes, remain)
  end

  def model_name
    candidate_models.first || DEFAULT_MODEL
  end

  def api_key
    ENV["ANTHROPIC_API_KEY"].to_s.strip
  end

  def sanitize_error_message(message)
    message.to_s
            .gsub(/sk-ant-[a-zA-Z0-9_-]+/, "[REDACTED]")
            .gsub(api_key, "[REDACTED]")
  end
end
