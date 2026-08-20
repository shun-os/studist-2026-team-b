require "net/http"
require "json"

# 画像自動編集（注釈生成）のダミー実装。
#
# 本番ではAWS Bedrock + Lambda + Sharpで実際に画像へ描画する想定
# （docs/ Image-Editing.md）だが、AWSインフラは使わずAnthropic直APIと
# Railsプロセス内で完結させる（docs/image_search_plan.md §4と同じ方針）。
# 描画自体（Sharp相当）はフロントエンドでのSVGオーバーレイに任せ、
# このサービスは「どこに何を追加するか」のJSONを返すところまでを担う。
class DummyImageAnnotationAssistant
  ENDPOINT = URI("https://api.anthropic.com/v1/messages")
  ANTHROPIC_VERSION = "2023-06-01"

  SYSTEM_PROMPT = <<~PROMPT
    あなたは業務マニュアルの画像編集アシスタントです。マニュアルの1ステップに使う画像と、そのステップの説明文を受け取り、初心者でも操作場所がひと目でわかるように、画像に追加すべき注釈（矢印・囲み・テキスト）をJSONで出力してください。画像そのものは生成せず、注釈の位置と内容だけを出力します。

    # 注釈の種類
    - rectangle: 重要な操作対象を囲む四角形
    - arrow: 操作すべき場所を指す矢印
    - text: 「①柔軟剤を入れる」のような短い説明文字

    # 座標のルール
    - すべて画像の幅・高さに対する0〜1の相対座標。
    - rectangle: x, y, width, height（左上を基準）
    - arrow: from [x, y], to [x, y]
    - text: x, y（テキストの左上）

    # 判断できない場合
    画像がぼやけている、暗い、何が写っているか判断できない場合は、無理に注釈を作らず annotations を空配列にし、reason にその理由を書いてください。

    # 出力形式
    必ず次のJSONのみを返す。前後に説明文やマークダウンを付けない。

    {
      "annotations": [
        { "type": "rectangle", "x": 0.0, "y": 0.0, "width": 0.0, "height": 0.0, "label": "" },
        { "type": "arrow", "from": [0.0, 0.0], "to": [0.0, 0.0] },
        { "type": "text", "x": 0.0, "y": 0.0, "text": "" }
      ],
      "reason": "この注釈にした理由、または注釈を付けられなかった理由を1文で"
    }
  PROMPT

  ANNOTATION_KEYS = %w[type x y width height label from to text].freeze

  Annotation = Struct.new(*ANNOTATION_KEYS.map(&:to_sym), keyword_init: true)
  Result = Struct.new(:annotations, :reason, keyword_init: true)

  def call(image_base64:, image_media_type:, step_description:)
    messages = build_messages(image_base64, image_media_type, step_description)
    response_text = request_claude(messages)
    parse_result(response_text)
  end

  private

  def build_messages(image_base64, image_media_type, step_description)
    [
      {
        role: "user",
        content: [
          { type: "image", source: { type: "base64", media_type: image_media_type, data: image_base64 } },
          { type: "text", text: step_description.presence || "この画像に必要な注釈を考えてください。" }
        ]
      }
    ]
  end

  def request_claude(messages)
    req = Net::HTTP::Post.new(ENDPOINT)
    req["x-api-key"] = ENV.fetch("ANTHROPIC_API_KEY")
    req["anthropic-version"] = ANTHROPIC_VERSION
    req["content-type"] = "application/json"
    req.body = {
      model: AnthropicModelConfiguration.model,
      max_tokens: 1024,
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
    annotations = (json["annotations"] || []).map { |a| Annotation.new(**a.slice(*ANNOTATION_KEYS).symbolize_keys) }
    Result.new(annotations: annotations, reason: json["reason"].to_s)
  rescue JSON::ParserError
    Rails.logger.warn("[DummyImageAnnotationAssistant] Claude応答のJSON解析に失敗: #{text.inspect}")
    Result.new(annotations: [], reason: "解析に失敗しました。もう一度お試しください。")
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
