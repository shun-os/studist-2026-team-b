require "json"
require "net/http"
require "uri"

class ClaudeManualSearch
  API_URL = URI("https://api.anthropic.com/v1/messages")
  API_VERSION = "2023-06-01"
  FALLBACK_MODELS = %w[claude-sonnet-4-6 claude-haiku-4-5-20251001 claude-opus-4-6].freeze

  class SearchError < StandardError; end

  def initialize(query:, manuals:)
    @query = query.to_s.strip
    @manuals = manuals
  end

  def call
    raise SearchError, "検索語を入力してください" if @query.blank?
    raise SearchError, "ANTHROPIC_API_KEY が設定されていません" if api_key.blank?

    ids = ranked_manual_ids
    ranked = ids.filter_map { |id| @manuals.find { |manual| manual.id == id } }
    ranked.map.with_index { |manual, index| { manual: manual, score: 1.0 - index * 0.1 } }
  end

  private

  def api_key
    ENV.fetch("ANTHROPIC_API_KEY", "").strip
  end

  def ranked_manual_ids
    http = Net::HTTP.new(API_URL.host, API_URL.port)
    http.use_ssl = true
    http.open_timeout = 15
    http.read_timeout = 45
    response = nil
    candidate_models.each do |model|
      request = Net::HTTP::Post.new(API_URL)
      request["content-type"] = "application/json"
      request["x-api-key"] = api_key
      request["anthropic-version"] = API_VERSION
      request.body = JSON.generate(payload(model))
      response = http.request(request)
      break unless response.code.to_i == 404
    end
    raise SearchError, "Claude API による検索に失敗しました (HTTP #{response.code})" unless response.is_a?(Net::HTTPSuccess)

    content = JSON.parse(response.body).fetch("content").find { |block| block["type"] == "text" }.fetch("text")
    parsed = JSON.parse(content.sub(/\A```json\s*|\s*```\z/, ""))
    Array(parsed["manual_ids"]).map(&:to_i).select { |id| @manuals.any? { |manual| manual.id == id } }.uniq.first(3)
  rescue JSON::ParserError, KeyError
    raise SearchError, "Claude API の検索結果を解析できませんでした"
  rescue Net::OpenTimeout, Net::ReadTimeout, SocketError
    raise SearchError, "Claude API に接続できませんでした"
  end

  def candidate_models
    ([ENV.fetch("ANTHROPIC_MODEL", "").strip] + FALLBACK_MODELS).uniq.reject(&:blank?)
  end

  def payload(model)
    {
      model: model,
      max_tokens: 120,
      temperature: 0,
      system: "あなたはマニュアル検索エンジンです。質問に最も関連するマニュアルを最大3件選びます。必ずJSONだけを返してください。形式は {\"manual_ids\":[1,2,3]} です。候補外のIDは返さないでください。",
      messages: [{ role: "user", content: "質問: #{@query}\n\n候補マニュアル:\n#{manuals_json}" }]
    }
  end

  def manuals_json
    JSON.generate(@manuals.map { |manual|
      { id: manual.id, title: manual.title, description: manual.description, tags: manual.tags.map(&:name),
        steps: manual.steps.map { |step| { title: step.title, description: step.description } } }
    })
  end
end
