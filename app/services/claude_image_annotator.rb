require "json"
require "net/http"
require "uri"

class ClaudeImageAnnotator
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
  TIMEOUT_SECONDS = 90

  class ConfigurationError < StandardError; end
  class ApiError < StandardError; end

  def self.enabled?
    ENV["ANTHROPIC_API_KEY"].to_s.strip.present?
  end

  def initialize(images:, instruction: nil, mode: :detect)
    @images = Array(images)
    @instruction = instruction.to_s.strip.presence
    @mode = mode
  end

  def call
    raise ConfigurationError, "ANTHROPIC_API_KEY が設定されていません" unless self.class.enabled?
    raise ApiError, "画像がありません" if @images.empty?

    response_body = request_analysis
    return parse_verify_response(response_body) if @mode == :verify
    return parse_choose_response(response_body) if @mode == :choose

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
    ([configured] + FALLBACK_MODELS + available_models).compact.uniq.reject(&:empty?)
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
      max_tokens: 3_500,
      temperature: 0,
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
    case @mode
    when :verify then verify_system_prompt
    when :choose then choose_system_prompt
    else detect_system_prompt
    end
  end

  def detect_system_prompt
    <<~PROMPT.strip
      あなたは現場マニュアル用の画像注釈ディレクターです。
      渡される写真には赤い 0〜10 の格子が重なっています。格子の数字を読んで位置を決めてください。
      元画像は再生成しません。

      ## 手順
      1. 格子を読む。左上が (0,0)、右下が (10,10)。細い線は 0.5 刻み
      2. このステップの操作対象だけを選ぶ（ボトル、ボタン、投入口など）。最大2つ
      3. 対象の輪郭を目で追い、四隅を小数第1位まで読む
      4. 輪郭のすぐ外側に gx1,gy1,gx2,gy2 を置く

      ## 座標（タイトに）
      - 格子座標 gx1,gy1,gx2,gy2（0〜10）。必ず小数第1位（例: 3.4）。整数に丸めない
      - 整数の格子線にスナップして大きく取らない
      - 各辺の余白は 0.15 格子以内。壁・棚・隣の物体を含めない
      - ボトルならポンプ先端〜底まで全体。下端を切らない
      - ボタンなら印字（「水量」「スタート」など）を中心にそのボタンだけ。パネル全体は囲まない
      - ボタンを注釈するときは、そのボタン自体に印字された文字を evidence に書き写す。
        機種名やロゴ（例: Compact Washer）は装飾でありボタンではない
      - 同じ種類の物が複数写っている場合、操作対象の1つだけに注釈する

      ## style の選び方（rectangle に必ず style を付ける）
      - "box": 手に取る物・確認する物など、輪郭を枠で示すのが分かりやすい対象（既定）
      - "arrow": ボタン・スイッチ・小さな操作部。矢印で指し示す
      - "circle": 丸いボタンやダイヤルなど、円で囲むのが自然な小さい対象
      - "spotlight": 投入口・エリアなど、周囲を暗くして注目させたい範囲
      矢印や円の位置は自分で計算しなくてよい。gx1,gy1,gx2,gy2 で対象を正確に囲めば、描画側が style に従って矢印や円を配置する。

      ## やってはいけないこと
      - 写真に写っていない物へ注釈を付けない（壁・天井・空中を指さない）
      - ステップ文に「洗剤」「スタート」とあっても、その物が写真に無ければ注釈しない
      - 人の指が指している場所を、無条件に操作対象にしない。ボタンの印字・形状を優先する
      - 色や中身を推測して「白」「青」など不正確な属性をラベルに書かない。見た目が明らかなときだけ書く
      - 同じ対象に複数の囲みを付けない
      - ラベルは12文字以内

      ## ラベルの書き方
      - 押す場所: 「スタート」「水量ボタン」など操作名
      - 入れる場所: 「柔軟剤投入口」
      - 確認する物: 「洗剤」「柔軟剤」など対象の名前。写真に2つあるときだけ区別する

      JSONのみ返す。説明文やコードブロックは付けない。
      {
        "images": [
          {
            "position": 1,
            "visible_objects": [
              {
                "name": "洗剤ボトル",
                "evidence": "白い液体のポンプボトル",
                "gx1": 2.3,
                "gy1": 3.6,
                "gx2": 4.1,
                "gy2": 8.8,
                "confidence": 0.9
              }
            ],
            "annotations": [
              {
                "type": "rectangle",
                "style": "box",
                "gx1": 2.3,
                "gy1": 3.6,
                "gx2": 4.1,
                "gy2": 8.8,
                "label": "洗剤",
                "color": "#EF4444"
              },
              {
                "type": "number",
                "text": "1"
              }
            ]
          }
        ]
      }

      visible_objects に無い対象へ annotations を付けてはいけない。
      confidence が 0.6 未満の対象は注釈しない。
    PROMPT
  end

  def verify_system_prompt
    <<~PROMPT.strip
      あなたは現場マニュアル写真の注釈位置を検品する検査員です。
      渡される画像には、赤い 0〜10 の格子と、候補の青い枠が描かれています。

      手順:
      1. まず青い枠の内側に写っている物を "content" に短く書く（例: 「Compact Washerの印字」「白いポンプボトル」）。
         印字された文字があれば必ずそれを読んで書く
      2. content が指示された対象と同じ物か判定し "match" に true/false を書く。
         「スタートボタン」に対して装飾の印字やロゴを囲んでいたら false
      3. 次の3点をチェックして "ok" を判定する。多少余白が大きいのは許容する
         - 対象違い: match が false → 不合格
         - はみ出し: 対象の一部（上端・下端・左右）が枠の外に出ている → 不合格。
           ボトルならポンプ先端から底まで、ボタンなら印字全体が枠内に必要
         - 極端な過大: 余白が各辺 1.0 格子を超えて大きい → 不合格

      合格基準は「正しい対象の全体が入っていること」であり、余白が 1.0 格子以内なら緩くても合格。
      正しい対象が写真のどこにも見当たらない場合のみ missing を true にする。

      不合格の場合は "problems" に該当する問題をすべて列挙する:
      - "cut_top": 対象の上部が枠の外に出ている
      - "cut_bottom": 対象の下部が枠の外に出ている
      - "cut_left": 対象の左部が枠の外に出ている
      - "cut_right": 対象の右部が枠の外に出ている
      - "too_large": 枠が対象より大きすぎる
      - "wrong_object": 対象と別の物を囲んでいる

      JSONのみ返す。
      合格: { "content": "水量ボタン", "match": true, "ok": true }
      不合格: { "content": "白い洗剤ボトル", "match": true, "ok": false, "problems": ["cut_top", "cut_right"] }
      対象違い: { "content": "Compact Washerの印字", "match": false, "ok": false, "problems": ["wrong_object"] }
      写っていない: { "content": "壁", "match": false, "ok": false, "missing": true }
    PROMPT
  end

  def choose_system_prompt
    <<~PROMPT.strip
      あなたは現場マニュアル写真の注釈位置を選定する検査員です。
      同じ写真に、異なる位置・大きさの青い枠を1つずつ描いた候補画像が複数渡されます。
      各候補画像の直前に「候補 A」「候補 B」のようにラベルが示されます。

      指示された対象の全体（上端から下端まで）を最も正確に囲んでいる候補を1つ選んでください。
      - 対象の一部が枠外に切れている候補より、全体が枠内に入っている候補を優先する
      - 全体が入っている候補が複数あれば、余白が最も小さい候補を選ぶ
      - 対象と別の物を囲んでいる候補は選ばない
      - 「検査員の所見」が渡された場合は、その問題を解消している候補を優先する

      JSONのみ返す。
      例: { "choice": "B" }
      どの候補も対象を囲めていない場合: { "choice": "none" }
    PROMPT
  end

  def user_content_blocks
    blocks = [
      {
        type: "text",
        text: user_instruction_text
      }
    ]

    @images.each_with_index do |image, index|
      position = image[:position].presence || (index + 1)
      blocks << {
        type: "text",
        text: image_context_text(image, position)
      }
      blocks << {
        type: "image",
        source: {
          type: "base64",
          media_type: image[:media_type].presence || "image/jpeg",
          data: image[:image_base64]
        }
      }
    end

    blocks
  end

  def user_instruction_text
    if @mode == :verify
      lines = [
        "青い枠は「#{@instruction.presence || '対象'}」を囲む候補です。",
        "枠が対象をタイトに囲めているか判定し、JSONで返してください。"
      ]
      return lines.join("\n")
    end

    if @mode == :choose
      target, note = @instruction.to_s.split("\n", 2)
      lines = [
        "対象: 「#{target.presence || '対象'}」",
        "候補は全部で #{@images.size} 個です。対象の全体を最も正確に囲む候補を1つ選び、JSONで返してください。"
      ]
      lines << "検査員の所見: #{note}" if note.present?
      return lines.join("\n")
    end

    lines = [
      "赤い格子（整数0〜10、細い線は0.5）が重なった写真です。対象の輪郭を小数第1位まで読んで gx1,gy1,gx2,gy2 を返してください。",
      "整数の格子に合わせて大きく取らないでください。壁や隣の物体は含めません。",
      "タイトルと説明はヒントです。写っていない物は無視してください。"
    ]
    lines << "追加の編集指示: #{@instruction}" if @instruction.present?
    lines.join("\n")
  end

  def image_context_text(image, position)
    return image[:context_text] if image[:context_text].present?

    lines = ["画像 #{position}"]
    if image[:width].to_i.positive? && image[:height].to_i.positive?
      lines << "格子: 横0〜10、縦0〜10。rectangle は gx1,gy1,gx2,gy2 のみ。"
    end
    lines << "ステップ番号: #{image[:step_number]}" if image[:step_number].present?
    lines << "タイトル: #{image[:title]}" if image[:title].present?
    lines << "説明: #{image[:description]}" if image[:description].present?
    lines << "写真に無い物（他ステップの対象）へ注釈を付けないこと。"
    lines.join("\n")
  end

  def parse_response(response_body)
    payload = JSON.parse(response_body)
    text = extract_text(payload)
    json_text = extract_json(text)
    parsed = JSON.parse(json_text)

    images = parsed["images"] || parsed["steps"]
    if images.blank? && (parsed["annotations"] || parsed["visible_objects"])
      images = [{
        "position" => 1,
        "annotations" => parsed["annotations"],
        "visible_objects" => parsed["visible_objects"]
      }]
    end

    Array(images).each_with_index.map do |item, index|
      position = item["position"].to_i
      position = index + 1 if position <= 0
      visible_objects = normalize_visible_objects(item["visible_objects"])
      {
        position: position,
        visible_objects: visible_objects,
        annotations: normalize_annotations(item["annotations"])
      }
    end
  rescue JSON::ParserError
    raise ApiError, "Claude API の応答を解析できませんでした"
  end

  # Verify mode: { ok: true } / { ok: false, box: {gx1..gy2} } / { ok: false, missing: true }
  def parse_verify_response(response_body)
    payload = JSON.parse(response_body)
    parsed = JSON.parse(extract_json(extract_text(payload)))
    {
      ok: parsed["ok"] == true,
      missing: parsed["missing"] == true,
      match: parsed.key?("match") ? parsed["match"] == true : true,
      content: parsed["content"].to_s.presence,
      problems: Array(parsed["problems"]).map(&:to_s) & %w[cut_top cut_bottom cut_left cut_right too_large wrong_object]
    }
  rescue JSON::ParserError
    raise ApiError, "Claude API の検証応答を解析できませんでした"
  end

  # Choose mode: returns the selected candidate label ("A".."Z") or nil.
  def parse_choose_response(response_body)
    payload = JSON.parse(response_body)
    parsed = JSON.parse(extract_json(extract_text(payload)))
    choice = parsed["choice"].to_s.strip.upcase
    choice.match?(/\A[A-Z]\z/) ? choice : nil
  rescue JSON::ParserError
    raise ApiError, "Claude API の候補選択応答を解析できませんでした"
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

  BOX_KEYS = %w[
    x y width height r text label color origin style
    x1 y1 x2 y2 left top right bottom cx cy
    gx1 gy1 gx2 gy2
  ].freeze

  def normalize_visible_objects(objects)
    Array(objects).filter_map do |item|
      confidence = item["confidence"].to_f
      next if item.key?("confidence") && confidence.positive? && confidence < 0.6

      object = { "name" => item["name"].to_s }
      BOX_KEYS.each { |key| object[key] = item[key] if item.key?(key) }
      object["confidence"] = confidence if confidence.positive?
      object
    end
  end

  def normalize_annotations(annotations)
    Array(annotations).filter_map do |item|
      type = item["type"].to_s.strip
      next unless %w[highlight rectangle circle arrow text number].include?(type)

      annotation = { "type" => type }
      BOX_KEYS.each { |key| annotation[key] = item[key] if item.key?(key) }
      annotation["from"] = item["from"] if item["from"].is_a?(Array)
      annotation["to"] = item["to"] if item["to"].is_a?(Array)
      annotation
    end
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
