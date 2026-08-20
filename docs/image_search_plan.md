# 画像検索機能の実装方針

> **ステータス:** 設計ドラフト v3（v2 のレビュー指摘を反映し、ユーザー体験・価値の観点で統合）
> **最終更新:** 2026-08-19
> **関連ドキュメント:** `docs/idea-memo.md`（§3 技術検討「画像検索」）、`docs/teachme_biz_chatbot_vector_search_plan.md`（テキストのベクトル検索。本機能はこれに依存する）、`docs/ Image-Editing.md`（画像編集機能。担当は別だが技術方針は揃えている）、`docs/image_search_value_proposal.md`（製品視点の提案書。課題・対象ユーザー・価値・検証方法はこちらに詳しい）
>
> **v2 → v3 の変更点:** ① `score` を 0〜1 正規化に統一（差し替えで閾値が壊れる問題を解消）／② Fallback を日本語 n-gram 部分一致に変更＋抽出テキストを単語列で返させる／③ `.default` ハードコードを廃止し env ベースのファクトリ `build` に／④ 画像 base64 化の責務を Client に一本化＋サイズ/MIME 検証を追加／⑤ vision のタイムアウト・リトライ・同時実行・API失敗時挙動を明記／⑥ score のエラー時契約を追加／⑦ 評価セットを枚数・曖昧ケース比率で数値化／⑧ `extracted_text` はデバッグ時のみ返却／⑨ §0「前提」を新設し、課題自体が未検証の仮説であることを明記／⑩ 採用方針（§3）にコスト起点ではない旨を明記。
>
> **レビュー反映（v3.1）:** §0/§1の課題根拠を「メンター伝聞」から「熊谷本人の実体験」に訂正／「検索チーム」を「意味ベース検索の実装側」に統一／アプリ内カメラ撮影と撮影ガイドをスコープ外化しファイル選択のみに変更／Accuracy指標は別途議論する旨を明記。
>
> **画像認識プロンプトの確定（v3.2）:** `ImageDescriptionClient#describe` の返り値を単語列の文字列から `ImageDescription`（keywords/confidence/reason）に変更し、画像認識段階でも「掴ませない」を判定できるようにした（§4.3）。実際のシステムプロンプトを明記。

## この機能が守るべき約束

**「わからない物を写真で聞けば、正しいマニュアルに辿り着ける。辿り着けないときは、辿り着けたフリをしない」。**

現場マニュアルは安全・品質の証跡であり、AIが曖昧な写真に対して**間違ったマニュアルを自信満々に返すこと**は、ユーザーが誤った手順を実行する事故に直結する。この設計は、その事故を起こさないことを検索精度の作り込みより上位の目的に置く。方式選定（画像→テキスト→検索）はこの目的への最短経路として維持し、判定はお題の見栄えではなく現場での実利で行う。

---

## 0. 前提：この機能が解く課題は、まだ検証されていない仮説

- Teachme Bizの検索で実際に確認されている失敗は、意味ベース検索の実装側が取り組む「言葉の表現ゆれ」（「ルームチェック」と検索しても「部屋の清掃」が引けない）。これは熊谷が短期バイト先の現場で実際に体験した具体的な失敗であり、伝聞ではなく実体験として扱ってよい。
- 一方、本ドキュメントが前提とする「機器の名前を知らないから検索できない」という課題は、`docs/idea-memo.md` §3 の技術検討メモ（ブレスト）が起点。ただしこちらも熊谷が同じ現場で実際に感じた課題であり、詳細は §1.1 と `docs/image_search_value_proposal.md` §1 を参照（現時点では担当者本人の実体験1件が根拠で、広いユーザー調査による裏付けではない点は変わらない）。
- 2026/08/18 のペアワーク（`docs/meeting/pair_work_meeting_minutes_2026-08-18-13:00.md`）で、実際にTeachme Bizを操作しながら洗い出した課題（①画像・サムネイル編集の自動化／②追加動画によるマニュアル編集／③コツ・ノウハウの補足表示）にも、「検索でわからない」「画像で検索したい」は含まれていない。
- そのため本ドキュメントは「課題が広く実証済み」という前提では書かない。以下の §1 は担当者本人の実体験を根拠にした仮説であることを踏まえて読んでほしい（詳細は `docs/image_search_value_proposal.md` §9）。

---

## 1. この機能が本当に解く課題（※§0の通り、現時点では仮説）

### 1.1 ユーザーの真の困りごと（担当者本人の実体験）

**「これは何か」の名前を知らないから、検索できないのではないか。** 熊谷が短期バイトの入れ替わりが多い現場で働いた際、道具に現場独自の呼び名が付いていて、正式名称を知らない新しく入った人はその道具のマニュアルを名前で検索できない、という状況を実際に経験した。テキスト検索（`teachme_biz_chatbot_vector_search_plan.md`）は自然文の質問を前提としており、「名前すら出てこない」状態の入り口が存在しない。写真はその欠けた入り口を埋める、という仮説（詳細な経験談は `docs/image_search_value_proposal.md` §1）。

- 入力: 洗濯機の柔軟剤投入口の写真（言葉にできない）
- 期待: 「洗濯機の使用方法」「お手入れ方法」に辿り着く

### 1.2 一番外せない体験【最優先】

**間違ったマニュアルを掴ませないこと。** 正しく当てることと同じか、それ以上に重要なのが「自信を持って外さないこと」。曖昧な写真に無理やりTop3を確信度高く提示すると、ユーザーは誤った安全・作業手順を信じて実行しかねない。この機能の成否は「当たった率」だけでなく「誤誘導しなかった率」で測る。これは§0の仮説が外れていた場合の被害を最小化する設計でもある。

---

## 2. 設計を貫く3原則

**原則1 ── 正直さ ＞ 精度の見栄え。**
確信が持てないときは「うまく認識できませんでした」と正直に返す。`idea-memo.md` の鉄則「AIは全自動にしない・AIが下書き→人が承認→ソース明示」を検索でも守る。抽出結果と根拠をユーザーに見せ、最終判断を人に残す。

**原則2 ── 最短で「壊れずに動く」経路を選ぶ。**
方式は画像→テキスト→既存テキスト検索の再利用。新規の画像埋め込み基盤を立てない分、ユーザーが機能に触れるまでが速く、意味ベース検索の実装側が精度検証まで作り込む資産に相乗りできる。

**原則3 ── 他チームに機能の生死を握らせない。**
意味ベース検索の実装側の本実装が間に合わなくても、フォールバックだけで「写真→テキスト→検索結果」の全パイプラインをデモ・評価できる状態を常に保つ。**ただしフォールバックは「実際に検索結果が返る」レベルで動くこと**（v2 の Fallback は日本語で空配列を返す欠陥があったため §5 で修正）。

---

## 3. 方式選定 ── 現場価値で判断する

**(b) 画像→テキスト→既存検索を採用し、(e) OCR/型番抽出を早期の上乗せ候補とする。** 判断軸は「画像解析が主役に見えるか」ではなく「現場で迷わず・裏切られずマニュアルに辿り着けるか」。

なお、この判断は実装コストの軽重が理由ではない。仮に(a)の方が本来コストが軽くても現場価値への到達が(b)より遅いなら(a)は選ばなかったし、逆に(b)が高コストでも現場価値への到達が最速なら(b)を選ぶ、という基準で一貫している。結果として今回はコストの軽さと到達速度が一致したため(b)を選んでいる。

| 方式 | 現場価値への到達 | 掴ませないの担保 | スケール |
| --- | --- | --- | --- |
| **(b) 画像→テキスト→既存検索【採用】** | 速い・壊れにくい | 正規化類似度の閾値で判定可 | ◎ |
| (a) 画像embedding類似度 | 基盤新設で遅い | 可（別基盤） | ○ |
| (c) LLM-as-Judge | PoC規模なら可 | 判定根拠は出せる | ×（件数増で破綻） |
| (f) 既存Tag分類 | 実装は最軽量 | タグ網羅性に依存 | △ |
| (e) OCR/型番抽出 | (b)への上乗せ | 型番一致で高精度 | ◎（併用） |
| (d) 古典的特徴量(非AI) | 不安定 | 低 | ○ |

(b)の弱点（画像を1文に圧縮し色・形のニュアンスが失われる）は方式を乗り換える理由ではなく、閾値ベースの正直な低信頼度表示を機能の中心に据える理由になる。まず(b)で動かし、精度が不十分な部位が特定できてから (a) や (e) を追加検討する。

---

## 4. 処理フロー（Phase 1）

```text
[Vue] 画像をアップロード（ファイル選択）
        ↓ POST /api/v1/manuals/image_search（multipart）
[Rails Controller]
        ↓ ① 画像バリデーション（MIME・サイズ上限・辺長）→ 不正なら 422
        ↓ ② 生の画像バイト列を ImageDescriptionClient にそのまま渡す（base64化はClientの責務）
[ImageDescriptionClient]  ← Anthropic Claude Messages API（vision入力）
        ↓ Client内で base64 化してプロンプトに埋め込む
        ↓ 画像の内容を判断し、ImageDescription{confidence, keywords, reason} を返す（§4.3）
        例: confidence=high, keywords=["洗濯機","柔軟剤","投入口"]
        ↓ タイムアウト / リトライ / API失敗時は例外を送出（§5.3・§4.1）
        ↓ keywords が空 → 検索せず「認識できませんでした」を返す
[ManualTextSearcher] （build で環境に応じ Fallback/Vector を選択：§5.2）
        ↓ SearchResult[] を取得（score は 0〜1 正規化類似度：§5.1）
[判定] 画像認識の confidence が low、または max(score) が閾値未満
       → 「認識できませんでした」＋（あれば）弱い参考候補
       confidence が high、かつ 閾値以上 → 検索結果を返す（extracted_text はデバッグ時のみ添付：§4.2）
        ↓
[Vue] 通常時: 「この画像は『◯◯』と判断し、関連マニュアルを表示しています」
      低信頼度時: 「うまく認識できませんでした」+ 参考候補（あれば）（§6）
```

画像編集機能（`docs/ Image-Editing.md` §1.5）と同様、AWS Bedrock/S3/Lambdaは使わず、Anthropic直APIとRailsプロセス内で完結させる。

### 4.1 レイテンシ・失敗ハンドリング

vision 呼び出しは秒単位でRailsのリクエストスレッドを占有する。同期HTTPで捌く前提のため、以下を明示的に設計に含める。

- **タイムアウト:** Anthropic呼び出しに固定タイムアウト（例 15s）。超過時は「時間内に認識できませんでした」を返し、スレッドを解放する。
- **リトライ:** 一時的失敗（5xx・レート制限）のみ指数バックオフで最大2回。バリデーションエラー等の恒久的失敗はリトライしない。
- **同時実行:** vision同時呼び出し数に上限（例: プロセスあたりN）。超過リクエストは即座に「混雑中」を返し、スレッドプールの枯渇を防ぐ。
- **API失敗時のUX:** 失敗は「掴ませない」の一形態として扱い、誤った結果ではなく明示的なエラーを返す（誤誘導より正直なエラーを優先）。

### 4.2 extracted_text の露出

`extracted_text` は切り分けに有用だが、常時レスポンスに含めるとフロントに内部挙動が露出する。**デバッグフラグ（`params[:debug]` or 環境変数）が立っているときのみ返却**し、通常のクライアント応答には含めない。ログには常に残す。

### 4.3 画像認識の確信度契約

**「掴ませない」は検索スコアの閾値（§6.1）だけでなく、画像認識そのものの確信度でも判定する。** `ImageDescriptionClient#describe` は単なる単語列ではなく、確信度と判断理由を含む構造体 `ImageDescription`（`keywords`, `confidence`, `reason`）を返す契約にする。画像がぼやけている・複数物体で対象が特定できない・そもそも業務上の道具ではない、といったケースを検索に投げる前の時点で弾けるようにするため。

```ruby
# app/services/image_description.rb
ImageDescription = Struct.new(:keywords, :confidence, :reason) do
  def initialize(keywords:, confidence:, reason:)
    raise ArgumentError, "confidence must be :high or :low" unless %i[high low].include?(confidence)
    super(keywords, confidence, reason)
  end
end
```

`ClaudeImageDescriptionClient` は、以下のシステムプロンプトで vision API を呼び出し、返ってきた JSON を `ImageDescription` にマッピングする。

```text
あなたは業務マニュアル検索の前処理を担当します。ユーザーがアップロードした1枚の画像を見て、それが「どの道具・機器・対象物か」を判断し、マニュアル検索に使う日本語の単語列を生成してください。

このシステムでは、間違った判断で誤ったマニュアルを自信満々に返すことが、ユーザーが誤った手順を実行する事故に直結します。したがって、正確に判断できないときに無理に断定しないことを、単語列の網羅性より優先してください。

# 手順
1. 画像に何が写っているかを観察する。
2. 業務上の道具・機器・対象物として特定できるかを判断する。
3. 特定できる場合のみ、検索クエリ用の単語列を生成する。
4. 自分の判断の確信度を評価する。

# 単語列のルール
- 特定できた対象物・部位・状態を表す日本語の名詞を、半角スペース区切りで 3〜6 語。
- 検索の邪魔になるため、色・背景・撮影環境など対象物と無関係な語は含めない。
- 一般名詞を優先し、確信が持てない固有名詞や型番は含めない。
- 例:「洗濯機 柔軟剤 投入口」「操作パネル ボタン 電源」

# 確信度の評価基準
次のいずれかに当てはまる場合は confidence を "low" にする:
- 画像がぼやけている・暗い・被写体が小さすぎて判別しづらい
- 複数の道具・機器が写っていて、どれが対象か特定できない
- 業務上の道具・機器・対象物が写っていない、または判別できない
- 特定はできるが、それが何かを一般名詞で言い切れない
上記に当てはまらず、対象物を明確に特定できる場合のみ confidence を "high" にする。判断に迷う場合は必ず "low" を選ぶ。

# 出力形式
必ず次の JSON のみを返す。前後に説明文を付けない。

{
  "confidence": "high" | "low",
  "keywords": ["語1", "語2", "..."],
  "reason": "confidenceをそう判断した理由を1文で。lowの場合は何が不足していたかを書く。"
}

confidence が "low" の場合でも、部分的に読み取れた語があれば keywords に入れてよい（参考候補として扱われる）。何も読み取れない場合は keywords を空配列にする。
```

**確信度が low でも検索は止めない。** keywords が空でない限りは検索を実行し、結果は「参考候補」として弱く提示する（§6）。keywords が空の場合のみ、検索を行わずに「認識できませんでした」を返す。

---

## 5. 依存の緩和（アダプタ＋フォールバック）

### 5.1 SearchResult とスコア契約

**`score` は必ず「0〜1 に正規化された類似度」と定義する。** これがインターフェースの中核契約であり、Fallback も Vector も同じ値域を返す。§6 の閾値判定はこの正規化スコアに対してのみ意味を持つ。

```ruby
# app/services/search_result.rb
# 全 ManualTextSearcher 実装が返す共通の型。score は 0.0〜1.0 の正規化類似度。
SearchResult = Struct.new(:manual, :score) do
  def initialize(manual:, score:)
    raise ArgumentError, "score must be in 0..1" unless (0.0..1.0).cover?(score)
    super(manual, score)
  end
end
```

- **返り値:** `SearchResult` の配列（score降順、最大 `top_k` 件）。該当なしは**空配列**。
- **例外時の契約:** 検索基盤の内部エラー（DB接続断・embed未実行など回復不能な状態）は**例外を送出**する。「該当なし（空配列）」と「壊れている（例外）」を混同しない。呼び出し側は例外を §4.1 の失敗ハンドリングで捕捉する。

### 5.2 差し替え機構

**`.default` のハードコードを廃止し、環境に応じて実装を選ぶファクトリ `build` にする。** これで Vector 実装が来たとき、env / feature flag の切り替えだけで本番・評価の両方が Vector に移る。

```ruby
# app/services/manual_text_searcher.rb
class ManualTextSearcher
  def search(query, top_k: 3)
    raise NotImplementedError
  end

  # 環境変数 or feature flag で実装を選択（.default ハードコードは廃止）
  def self.build
    case ENV.fetch("MANUAL_SEARCH_BACKEND", "fallback")
    when "vector" then VectorManualTextSearcher.new
    else               FallbackManualTextSearcher.new
    end
  end
end

# app/services/image_description_client.rb
class ImageDescriptionClient
  # 返り値は ImageDescription（keywords:, confidence: :high|:low, reason:）（§4.3）
  def describe(image_bytes)
    raise NotImplementedError
  end

  def self.build
    case ENV.fetch("IMAGE_DESCRIPTION_BACKEND", "stub")
    when "claude" then ClaudeImageDescriptionClient.new
    else               StubImageDescriptionClient.new
    end
  end
end
```

段階（env の切り替えで遷移する）:

```text
Stub（IMAGE_DESCRIPTION_BACKEND=stub・配線確認）
   ↓
Fallback（MANUAL_SEARCH_BACKEND=fallback・日本語n-gramで実際に結果が返る）
   ↓
Vector（MANUAL_SEARCH_BACKEND=vector・意味ベース検索の実装側の本実装に接続）
```

### 5.3 意味ベース検索の実装側と事前合意すべき契約

- **メソッド名・引数:** `search(query, top_k:)` でよいか / クエリはString か
- **score の値域・意味:** **0〜1 の正規化類似度で確定させる**（コサイン類似度をそのまま返すなら 0〜1 に収まる旨を確認）
- **返り値:** `SearchResult`（`manual:`, `score:`）の配列か。該当なしは空配列か
- **エラー時の契約:** 検索失敗・例外時は例外送出か、空配列か。`embed_all` 的なバッチ未実行時の挙動（空配列 or 例外）
- **名前空間・配置場所:** `app/services/manual_search_service.rb` で確定か

### 5.4 実装コード

```ruby
# app/services/vector_manual_text_searcher.rb
# 意味ベース検索の実装側の ManualSearchService を SearchResult 契約に変換する薄いラッパー
class VectorManualTextSearcher < ManualTextSearcher
  def search(query, top_k: 3)
    ManualSearchService.new.search(query, top_k: top_k).map do |r|
      SearchResult.new(manual: r[:manual], score: r[:score]) # score は 0〜1 前提（§5.3で合意）
    end
  end
end

# app/services/fallback_manual_text_searcher.rb
# 意味ベース検索の実装を待たずに動く簡易版。日本語 n-gram 部分一致＋正規化スコア。
class FallbackManualTextSearcher < ManualTextSearcher
  NGRAM = 2

  def search(query, top_k: 3)
    grams = ngrams(query)
    return [] if grams.empty?

    Manual.all.map { |m|
      text = [m.title, m.description, *m.steps.map(&:title), *m.steps.map(&:description)].join("\n")
      hit  = grams.count { |g| text.include?(g) }
      SearchResult.new(manual: m, score: hit.to_f / grams.size) # 0〜1 に正規化
    }.select { |r| r.score > 0 }
     .sort_by { |r| -r.score }
     .first(top_k)
  end

  private

  # 日本語は空白/句読点で単語分割できないため 2-gram 部分一致にする
  def ngrams(query)
    normalized = query.gsub(/[\s、。]/, "")
    return [] if normalized.length < NGRAM
    normalized.chars.each_cons(NGRAM).map(&:join).uniq
  end
end
```

```ruby
# app/services/stub_image_description_client.rb（配線確認用：固定の結果を返す）
class StubImageDescriptionClient < ImageDescriptionClient
  def describe(image_bytes)
    ImageDescription.new(keywords: %w[洗濯機 柔軟剤 投入口], confidence: :high, reason: "stub固定値")
  end
end

# app/services/claude_image_description_client.rb
class ClaudeImageDescriptionClient < ImageDescriptionClient
  SYSTEM_PROMPT = <<~PROMPT
    あなたは業務マニュアル検索の前処理を担当します。ユーザーがアップロードした1枚の画像を見て、
    それが「どの道具・機器・対象物か」を判断し、マニュアル検索に使う日本語の単語列を生成してください。
    （プロンプト全文は §4.3 参照。確信が持てない場合は confidence: "low" とし、単語列の網羅性より
    誤った断定をしないことを優先する）
  PROMPT

  def describe(image_bytes)
    # Client内で base64 化（base64化はClientの責務に一本化）。
    # タイムアウト・リトライは §4.1 に従う。一時的失敗以外は例外送出（§5.3）。
    # vision APIの応答（§4.3のJSON形式）をパースして ImageDescription にマッピングする。
    json = call_vision_api(image_bytes, system: SYSTEM_PROMPT) # 実装は省略
    ImageDescription.new(
      keywords: json["keywords"],
      confidence: json["confidence"].to_sym,
      reason: json["reason"]
    )
  end
end
```

```ruby
# app/controllers/api/v1/manuals_controller.rb
# POST /api/v1/manuals/image_search
ALLOWED_IMAGE_TYPES = %w[image/jpeg image/png image/webp].freeze
MAX_IMAGE_BYTES     = 5 * 1024 * 1024 # 5MB（Anthropic画像制約に合わせる）
CONFIDENCE_THRESHOLD = 0.5 # 暫定値。評価セットのscore分布を見て§6.1の基準で調整する

def image_search
  image = params[:image]
  return render_unprocessable("画像が必要です") if image.blank?
  return render_unprocessable("対応していない画像形式です") unless ALLOWED_IMAGE_TYPES.include?(image.content_type)
  return render_unprocessable("画像サイズが大きすぎます") if image.size > MAX_IMAGE_BYTES
  # render_unprocessable: 422を返すprivateヘルパー（実装省略）

  description = ImageDescriptionClient.build.describe(image.read) # 生バイト列を渡す。ImageDescription を返す（§4.3）
  return render json: low_confidence_payload([], description) if description.keywords.empty?

  query   = description.keywords.join(" ")
  results = ManualTextSearcher.build.search(query, top_k: 3)

  low_confidence = description.confidence == :low || results.empty? || results.first.score < CONFIDENCE_THRESHOLD
  if low_confidence
    return render json: low_confidence_payload(results, description)
    # low_confidence_payload: 低信頼度レスポンスを組み立てるprivateヘルパー（実装省略）
  end

  payload = { results: results.map { |r| { id: r.manual.id, title: r.manual.title, similarity: r.score } } }
  payload[:extracted_text] = query if debug_enabled? # デバッグ時のみ（debug_enabled?はprivateヘルパー、実装省略）
  render json: payload
rescue Anthropic::Error, ManualSearchError => e
  # 誤った結果ではなく明示的なエラーを返す（誤誘導より正直なエラー）
  render json: { error: "画像をうまく処理できませんでした", retriable: e.retriable? }, status: :bad_gateway
end
```

---

## 6. 「掴ませない」の具体設計【この機能の中心・最優先実装】

**低信頼度時の正直な表示を、精度向上より先にMVPへ入れる。** 実装コストはほぼゼロだが、誤誘導という最大リスクを直接抑える。判定は2段階で行う：①画像認識自体の確信度（`ImageDescription#confidence`、§4.3）、②検索結果のスコア（§6.1の閾値）。どちらかが低ければ低信頼度扱いにする。

- 画像認識の `confidence` が `:low`、または `max(score)` が閾値未満 → 「うまく認識できませんでした」＋（あれば）弱い参考候補を控えめに提示
- 通常時も「この画像を『◯◯』と判断しました」と抽出テキストを明示し、根拠を人が確認できるようにする
- API失敗・タイムアウトも「掴ませない」の一形態として、誤結果ではなく明示的なエラーを返す（§4.1）

### 6.1 閾値の決め方

**閾値は勘で置かず、評価セットから決める。** score が 0〜1 に正規化されたことで、Fallback/Vector で同じ閾値の議論ができる。正解が取れているケースの score 分布と、外している／曖昧なケースの分布を見て、「誤誘導を最小化する」点に閾値を寄せる（Top1精度を最大化する点ではなく）。誤って自信満々に返す方が、正直に「わからない」と言うより有害という前提で調整する。

---

## 7. 精度検証

**意味ベース検索の実装側の Top1/Top3 Accuracy を踏襲しつつ、「誤誘導率」を追加する。** 抽出テキスト `extracted_text` をログに残し、失敗を「画像→テキスト抽出が悪い」のか「テキスト検索自体が悪い」のかで切り分ける。

> Accuracy が指標として適切かどうかは未確定（レビューで指摘あり）。評価指標は後日あらためて議論する。

1. **評価セットは 20枚以上**。うち **約1/3を曖昧ケース**（同じ見た目の部品が複数マニュアルにまたがる／機器全体が写っていない／文字がかすれている）として意図的に含める。§8 で曖昧写真をリスクに挙げている以上、それを検証できる枚数・比率にする。
2. 各写真に「期待するマニュアル」を人力でラベル付け（ground truth）。曖昧ケースには「正しくは低信頼度と判定されるべき」ラベルも許容する。
3. `ImageDescriptionClient.build` → `ManualTextSearcher.build` のパイプラインを通し、Top1/Top3 Accuracy を計測（本番と同じ `build` 経由で計測する）。
4. **追加指標:** 低信頼度で正しく「わからない」と言えた率／誤って自信満々に外した率（誤誘導率）。
5. **§0の検証**: §0の課題は現時点で担当者本人の実体験1件が根拠。今回のインターン期間内で現実的に実施できる範囲（追加の実体験の言語化、既存の問い合わせ・レビューの再確認など）で裏付けを補強し、課題自体が薄いとわかった場合は機能の優先度を見直す（`docs/image_search_value_proposal.md` §9）。

```ruby
# lib/tasks/image_search_eval.rake
namespace :image_search do
  task eval: :environment do
    cases = [
      { image: "spec/fixtures/washer_softener_slot.jpg", expected: "洗濯機の使用方法", ambiguous: false },
      # ... 20件以上、うち約1/3は ambiguous: true
    ]
    description_client = ImageDescriptionClient.build # 本番と同じファクトリ経由
    search_service     = ManualTextSearcher.build
    top1 = top3 = misleading = 0
    cases.each do |c|
      description = description_client.describe(File.read(c[:image])) # ImageDescription を返す（§4.3）
      text        = description.keywords.join(" ") # search には文字列化してから渡す
      results     = search_service.search(text, top_k: 3)
      titles      = results.map { |r| r.manual.title }
      top1 += 1 if titles.first == c[:expected]
      top3 += 1 if titles.include?(c[:expected])
      # 誤誘導: 曖昧ケースなのに閾値以上の自信（画像認識・検索スコアとも高信頼）で誤ったTop1を返した
      misleading += 1 if c[:ambiguous] && !titles.empty? && description.confidence == :high &&
                          results.first.score >= CONFIDENCE_THRESHOLD && titles.first != c[:expected]
      puts "#{c[:image]} => \"#{text}\" (confidence=#{description.confidence}) => #{titles} (top1_score=#{results.first&.score})"
    end
    puts "Top1: #{top1}/#{cases.size} / Top3: #{top3}/#{cases.size} / 誤誘導: #{misleading}"
  end
end
```

---

## 8. MVPスコープと懸念

### 8.1 対応する（優先順）

- **低信頼度時の正直な表示（最優先）**
- 画像アップロード（ファイル選択）＋ **サイズ・MIME バリデーション**
- Claude vision による画像→テキスト抽出（**単語列で返させる**）
- 既存/実装予定のテキスト検索への連携（**env で Fallback→Vector 切替**）
- **正規化スコア（0〜1）に基づく閾値判定**
- Top3表示 ＋ Top1/Top3 Accuracy ＋ 誤誘導率の評価（**20枚以上・曖昧1/3**）

### 8.2 最初は対応しない

- 画像同士の類似度検索（アプローチ(a)。(b)で価値検証してからでも遅くない）
- 複数物体が写った場合の絞り込みUI（当面は「低信頼度時の正直な表示」でカバー）
- **アプリ内でのカメラ撮影**（技術難易度・実装コストの都合でスコープ外。既存の写真をファイル選択でアップロードする形のみ対応）

### 8.3 残る懸念

- **§0の仮説が外れている可能性**：課題そのものが実証されていないため、精度を作り込む前に軽量な検証を挟むことを推奨する（`docs/image_search_value_proposal.md` §9）
- **画像→テキスト変換で情報が失われる**：色・形の類似性はテキスト化すると失われやすい。抽出テキストの質が検索精度の上限を決める
- **vision のレイテンシとスレッド占有**：同期呼び出しがRailsスレッドを占有。§4.1 のタイムアウト・同時実行上限・リトライで抑えるが、負荷が上がれば非同期化（ジョブ化）を再検討
- **Vector へ差し替える際の合意**：§5.3 のインターフェース契約（特に score の値域・エラー時挙動）を意味ベース検索の実装側と事前合意が必須
- **閾値設定が緩いと誤誘導リスクが再燃**：評価セットの曖昧ケースで継続的に検証する
- **Fallback の n-gram 部分一致は精度が粗い**：あくまで配線確認・デモ用。本番精度は Vector 前提
- **画像サイズ超過時は現状エラーで拒否**：ユーザーが撮影・選択し直す手間が発生する。自動圧縮してから処理する案もあり得るが、実装が複雑になるため今回のスコープでは見送り、将来の改善候補として残す
