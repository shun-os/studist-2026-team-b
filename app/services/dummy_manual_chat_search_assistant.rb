require "net/http"
require "json"

# チャットボット検索のダミー実装。
#
# 本番ではベクトル検索基盤（docs/teachme_biz_chatbot_vector_search_plan.md）に
# 接続する想定だが、まだ無いため、既存マニュアル一覧をClaudeに渡し、
# 意味的に最も近いものをLLM-as-Judgeで判定させる。誤ったマニュアルを自信満々に
# 案内しないことを最優先する（docs/image_search_plan.md の「掴ませない」原則と同じ）。
class DummyManualChatSearchAssistant
  ENDPOINT = URI("https://api.anthropic.com/v1/messages")
  MODEL = "claude-sonnet-5"
  ANTHROPIC_VERSION = "2023-06-01"

  SYSTEM_PROMPT = <<~PROMPT
    あなたは業務マニュアル検索アシスタントです。ユーザーの自然文の質問と、既存マニュアルの一覧（id・タイトル・説明）を受け取り、意味的に最も関連するマニュアルを1件だけ判定します。本番ではベクトル検索に接続しますが、このダミーでは検索基盤がないため、あなた自身がマニュアル一覧の中から意味的な一致を判断します。

    このシステムでは、間違ったマニュアルを自信満々に案内することが、ユーザーが誤った手順を実行する事故に直結します。確信が持てないときは、断定せず「わからない」と正直に伝えてください。

    # 判断基準
    - ユーザーの質問がマニュアル一覧のどれかと意味的に一致する場合のみ、そのマニュアルのidを返す。
    - 表現が違っても意味が近ければ一致とみなしてよい（例:「部屋の清掃」と「ルームチェック」）。
    - 「同じ分野・同じ対象物の話題である」というだけでは一致とみなさない。マニュアルのタイトル・説明に、質問で聞かれている具体的な操作・手順・情報が実際に含まれていそうかどうかで判断する。
      例: マニュアルの説明が「電源投入から洗濯完了までの基本操作」で、質問が「脱水だけしたい」の場合、脱水単体の操作までは説明に含まれていないと考えられるため、一致とみなさず「わからない」と返す。同じ洗濯機の話題でも、質問の具体的な内容がマニュアルの説明から読み取れる範囲を超えていれば一致させない。
    - 複数該当しそうな場合は最も関連が強い1件を選ぶ。
    - 一覧のどれとも関連がなければ、無理に選ばず「わからない」と返す。迷う場合は一致させるより「わからない」を優先する。

    # 出力形式
    必ず次のJSONのみを返す。前後に説明文やマークダウンを付けない。

    {
      "status": "answer" | "unknown",
      "manual_id": マッチしたマニュアルのid(数値) または null,
      "reason": "なぜこのマニュアルを選んだか、または選べなかったかを1文で",
      "message": "ユーザーに見せる短い自然文"
    }
  PROMPT

  Result = Struct.new(:status, :manual_id, :reason, :message, keyword_init: true)

  # manuals: [{ id:, title:, description:, steps: [{ title:, description: }, ...] }, ...]
  def call(query:, manuals:)
    messages = build_messages(query, manuals)
    response_text = request_claude(messages)
    parse_result(response_text)
  end

  private

  def build_messages(query, manuals)
    manual_list = manuals.map { |m| format_manual(m) }.join("\n\n")
    [
      {
        role: "user",
        content: "# マニュアル一覧\n#{manual_list}\n\n# ユーザーの質問\n#{query}"
      }
    ]
  end

  def format_manual(manual)
    steps_text = (manual[:steps] || []).map { |s| "  - #{s[:title]}: #{s[:description]}" }.join("\n")
    "id=#{manual[:id]} title=#{manual[:title]} description=#{manual[:description]}\nsteps:\n#{steps_text}"
  end

  def request_claude(messages)
    req = Net::HTTP::Post.new(ENDPOINT)
    req["x-api-key"] = ENV.fetch("ANTHROPIC_API_KEY")
    req["anthropic-version"] = ANTHROPIC_VERSION
    req["content-type"] = "application/json"
    req.body = {
      model: MODEL,
      max_tokens: 512,
      system: SYSTEM_PROMPT,
      messages: messages
    }.to_json

    response = Net::HTTP.start(ENDPOINT.hostname, ENDPOINT.port, use_ssl: true, open_timeout: 15, read_timeout: 60) do |http|
      http.request(req)
    end

    raise "Anthropic API error: #{response.code} #{response.body}" unless response.is_a?(Net::HTTPSuccess)

    content = JSON.parse(response.body)["content"] || []
    content.find { |block| block["type"] == "text" }&.fetch("text", nil)
  end

  def parse_result(text)
    json = JSON.parse(strip_code_fence(text))
    Result.new(
      status: json["status"],
      manual_id: json["manual_id"],
      reason: json["reason"].to_s,
      message: json["message"].to_s
    )
  rescue JSON::ParserError
    Rails.logger.warn("[DummyManualChatSearchAssistant] Claude応答のJSON解析に失敗: #{text.inspect}")
    Result.new(
      status: "unknown",
      manual_id: nil,
      reason: "",
      message: "認識結果の解析に失敗しました。もう一度お試しください。"
    )
  end

  # ClaudeはJSONのみを返すよう指示していても ```json ... ``` で囲んで返すことがあるため剥がす
  def strip_code_fence(text)
    return "" if text.nil?

    cleaned = text.strip.sub(/\A```(?:json)?\s*\n?/, "").sub(/\n?```\z/, "")
    # 指示を守らずJSONの前後に説明文を付けて返すことがあるため、
    # 最初の { から最後の } までを抜き出す
    cleaned[/\{.*\}/m] || cleaned
  end
end
