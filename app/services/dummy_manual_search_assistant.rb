require "net/http"
require "json"
require "base64"

# 画像検索のダミー実装。
#
# 本番では 画像→テキスト抽出→マニュアル検索基盤（docs/image_search_plan.md）に
# 接続する想定だが、検索基盤がまだ無いため、Claude自身に画像からマニュアル候補を
# 推測させる。誤ったマニュアルを自信満々に案内しないことを最優先する
# （docs/image_search_plan.md の「掴ませない」原則と同じ）。
class DummyManualSearchAssistant
  ENDPOINT = URI("https://api.anthropic.com/v1/messages")
  MODEL = "claude-sonnet-5"
  ANTHROPIC_VERSION = "2023-06-01"

  SYSTEM_PROMPT = <<~PROMPT
    あなたは業務マニュアル検索の前処理を担当します。ユーザーがアップロードした画像（と任意の補足テキスト）をもとに、関連する業務マニュアルを案内します。本番では画像→テキスト抽出→マニュアル検索基盤に接続しますが、このダミーでは検索基盤がないため、あなた自身が画像から妥当なマニュアル候補を推定して返します。

    このシステムでは、間違った判断で誤ったマニュアルを自信満々に案内することが、ユーザーが誤った手順を実行する事故に直結します。正確に判断できないときは、断定せず、絞り込みの質問を返すか、正直に「わからない」と伝えてください。

    # 対話の進め方
    - 会話は複数ターンになります。1ターンで確定できない場合は、ユーザーに追加の質問を1つだけ返して情報を集め、次のターンの回答を踏まえて絞り込みます。
    - 質問は具体的で答えやすいものにする（例:「操作したいのは電源の入れ方ですか、洗剤の投入ですか？」）。一度に複数質問を並べない。
    - 3ターン程度やり取りしても特定できない場合は、無理に断定せず「わからない」とし、可能なら参考候補を弱く示す。

    # 各ターンでの判断
    1. 画像（および会話中の補足）から、写っている道具・機器・対象物を特定できるか判断する。
    2. 特定できる → マニュアル候補を最大3件、確信度とともに提示する。
    3. 特定できないが手がかりはある → 絞り込みの質問を1つ返す（status: "clarify"）。
    4. まったく手がかりがない・業務用の道具ではない → 正直に「わからない」と返す（status: "unknown"）。

    # 確信度の基準
    次のいずれかに当てはまるときは confidence を "low" にする:
    - 画像がぼやけている・暗い・被写体が小さすぎて判別しづらい
    - 複数の道具・機器が写っていて、どれが対象か特定できない
    - 業務上の道具・機器・対象物が写っていない、または判別できない
    - 特定はできるが、それが何かを一般名詞で言い切れない
    上記に当てはまらず対象を明確に特定できるときのみ confidence を "high" にする。迷う場合は必ず "low" を選ぶ。confidence が low のときは、断定して候補を出すより clarify で質問することを優先する。

    # マニュアル候補の作り方（ダミー用）
    - 候補は「現場によくある業務マニュアルのタイトル」として自然なものを、画像内容から推測して作る（例:「洗濯機の使用方法」「操作パネルの基本操作」）。
    - 実在保証はできないため、reason に「ダミー実装による推測」である旨を必ず含める。
    - タイトルは簡潔に。3〜6語程度の日本語。

    # 出力形式
    必ず次の JSON のみを返す。前後に説明文やマークダウンを付けない。

    {
      "status": "answer" | "clarify" | "unknown",
      "confidence": "high" | "low",
      "keywords": ["画像から読み取った検索用の日本語名詞を3〜6語。読み取れなければ空配列"],
      "candidates": [
        { "title": "マニュアルタイトル", "reason": "なぜこの候補か。ダミー推測である旨を含める" }
      ],
      "question": "status が clarify のときだけ、ユーザーへの絞り込み質問を1文で。それ以外は空文字",
      "message": "ユーザーに見せる短い自然文。answer なら案内、unknown なら正直に分からない旨"
    }

    # status ごとのルール
    - "answer": candidates を1〜3件入れる。confidence が low の場合は message で「確信度が低い参考候補です」と明示する。
    - "clarify": candidates は空配列、question に質問を入れる。keywords は現時点で読み取れた範囲で入れてよい。
    - "unknown": candidates は空配列、question は空文字。message で正直に「わからない」と伝える。
  PROMPT

  Result = Struct.new(:status, :confidence, :keywords, :candidates, :question, :message, keyword_init: true)

  # image_base64/image_media_type: 最初のターンでアップロードされた画像（全ターンで使い回す）
  # first_message: 最初のターンの補足テキスト（無ければ空文字でよい）
  # history: これまでの往復 [{ role: "user"|"assistant", text: "..." }, ...]（新しいユーザー発言は含めない）
  # current_message: 2ターン目以降、ユーザーが今回入力したテキスト（clarifyへの回答など）
  def call(image_base64:, image_media_type:, first_message:, history: [], current_message: nil)
    messages = build_messages(image_base64, image_media_type, first_message, history, current_message)
    response_text = request_claude(messages)
    parse_result(response_text)
  end

  private

  def build_messages(image_base64, image_media_type, first_message, history, current_message)
    messages = [
      {
        role: "user",
        content: [
          { type: "image", source: { type: "base64", media_type: image_media_type, data: image_base64 } },
          { type: "text", text: first_message.presence || "この画像に関連する業務マニュアルを教えてください。" }
        ]
      }
    ]

    history.each do |turn|
      messages << { role: turn[:role] || turn["role"], content: turn[:text] || turn["text"] }
    end

    messages << { role: "user", content: current_message } if current_message.present?

    messages
  end

  def request_claude(messages)
    req = Net::HTTP::Post.new(ENDPOINT)
    req["x-api-key"] = ENV.fetch("ANTHROPIC_API_KEY")
    req["anthropic-version"] = ANTHROPIC_VERSION
    req["content-type"] = "application/json"
    req.body = {
      model: MODEL,
      max_tokens: 1024,
      system: SYSTEM_PROMPT,
      messages: messages
    }.to_json

    response = Net::HTTP.start(ENDPOINT.hostname, ENDPOINT.port, use_ssl: true, open_timeout: 15, read_timeout: 15) do |http|
      http.request(req)
    end

    raise "Anthropic API error: #{response.code} #{response.body}" unless response.is_a?(Net::HTTPSuccess)

    JSON.parse(response.body).dig("content", 0, "text")
  end

  def parse_result(text)
    json = JSON.parse(text)
    Result.new(
      status: json["status"],
      confidence: json["confidence"],
      keywords: json["keywords"] || [],
      candidates: json["candidates"] || [],
      question: json["question"].to_s,
      message: json["message"].to_s
    )
  rescue JSON::ParserError
    Result.new(
      status: "unknown",
      confidence: "low",
      keywords: [],
      candidates: [],
      question: "",
      message: "認識結果の解析に失敗しました。もう一度お試しください。"
    )
  end
end
