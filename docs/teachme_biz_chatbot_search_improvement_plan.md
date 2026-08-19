# チャットボット設計ドキュメント（意味ベース検索の精度改善）

> **ステータス:** レビュー依頼中（Phase 1 実装着手）
> **担当:** 検索機能
> **最終更新:** 2026-08-19

このドキュメントはチームの実装計画書 `docs/teachme_biz_chatbot_vector_search_plan.md`（PR #7）に整合させています。まず **Phase 1（ベクトル検索のみ）** でベースライン精度を作り、評価後に **Phase 2（クエリ拡張・リランク）** を段階追加する方針です。

## 0. 前提（メンター指摘＋チーム合意）

- 現行 Teachme Biz のAI検索は **100%ベクトル検索**（キーワード要素なし）。「ルームチェック」と「部屋の清掃」が引けなかったのは、使用モデルでベクトルが「遠い」と判定されたため（Kota Mizuno さん指摘）。
- チームの進め方は **Phase 1 → 評価 → Phase 2**。最初から改善機能を盛らず、ベクトル検索のみのベースラインを数字で押さえてから改善する（PR #7、shun-os approve 済み）。
- バックエンドは **Rails 8.1 + SQLite**。現状 `ManualsController` は index/create/show/update のみで、検索エンドポイント・埋め込み処理はこれから実装。

---

# Phase 1：ベクトル検索のみ（今回のMVP）

## 1. スコープ

自然な言葉の質問から、関連マニュアルを Top3 で返す最小構成。改善処理（クエリ拡張・リランク）は入れない。

```
ユーザー入力
    ↓
Embedding（クエリをベクトル化）
    ↓
ベクトル検索（マニュアルVectorとの類似度計算）
    ↓
類似度の高い Top3 を取得
    ↓
チャット形式で関連マニュアルを表示
```

## 2. 検索対象テキスト（計画書で確定）

以下をまとめて1件の検索用テキストにして埋め込む。

- マニュアルタイトル
- マニュアル説明文
- 各ステップのタイトル
- 各ステップの説明文

対応モデルは既存の Manual / Step / Tag。`ManualsController`（`app/controllers/api/v1/manuals_controller.rb`）の構造と一致。

## 3. 実装タスク

1. 埋め込みモデルの選定（§5 の未確定事項）
2. マニュアル検索用テキストの生成（上記4フィールドを連結）
3. 各マニュアルを埋め込み → ベクトルを保存（SQLite想定。件数が小さいので当面は総当たり類似度でも可）
4. `ManualsController` に `search` エンドポイントを追加（クエリを受け取り Top3 を返す）
5. フロントでチャット形式表示
6. 検索結果と similarity score の記録

## 4. 評価（ベースライン）

計画書のテストデータで Top1 / Top3 Accuracy を測る。

| ユーザー入力 | 期待マニュアル |
| --- | --- |
| 部屋の清掃 | ルームチェック |
| 部屋をきれいにしたい | ルームチェック |
| 洗濯する方法 | 洗濯機の使用方法 |
| 洗剤はどこに入れる？ | 洗濯機の使用方法 |
| 客室を確認したい | ルームチェック |

記録するもの：query / expected / Top1・Top3 の結果 / similarity score / 正解可否。これが Phase 2 の改善効果を測る基準線になる。

## 5. 未確定事項：埋め込みモデル（Phase 1 で選定する項目）

東京リージョン（ap-northeast-1）で利用可能な候補（2025/11 モデルカタログで確認済み）。

| モデル | モデルID | 次元 | 多言語 |
| --- | --- | --- | --- |
| Cohere Embed Multilingual v3 | `cohere.embed-multilingual-v3` | 1024 | 日本語含む100言語以上・言語横断対応 |
| Amazon Titan Text Embeddings V2 | `amazon.titan-embed-text-v2:0` | 256/512/1024 | 英語最適化（多言語はプレビュー扱い） |

日本語マニュアル中心＋将来の多言語対応を見込むなら **Cohere Embed Multilingual v3** が有力。クエリ側とドキュメント側で `input_type` を `search_query` / `search_document` に使い分ける点に注意。

## 6. Phase 1 実装設計（埋め込み後差し）

埋め込み手段が未確定でも組めるよう、埋め込みだけ `EmbeddingClient` インターフェースで後差しにする。

### (a) マニュアルにベクトルカラムを追加

```ruby
# db/migrate/xxxx_add_embedding_to_manuals.rb
class AddEmbeddingToManuals < ActiveRecord::Migration[8.1]
  def change
    add_column :manuals, :embedding, :text        # JSON配列を文字列で保存
    add_column :manuals, :embedded_at, :datetime   # 再埋め込み判定用
  end
end
```

### (b) 検索用テキスト生成

```ruby
# app/models/manual.rb
class Manual < ApplicationRecord
  has_many :steps
  has_many :tags

  def search_text
    parts = [title, description]
    steps.order(:position).each do |step|
      parts << step.title
      parts << step.description
    end
    parts.compact.join("\n")
  end

  def embedding_vector
    embedding.present? ? JSON.parse(embedding) : nil
  end
end
```

### (c) 埋め込みクライアントの抽象化

```ruby
# app/services/embedding_client.rb
class EmbeddingClient
  def embed(text, input_type: :document)
    raise NotImplementedError
  end

  def self.default
    StubEmbeddingClient.new # ENV["EMBEDDING_PROVIDER"] で切り替える想定
  end
end

# app/services/stub_embedding_client.rb
# 決まるまでの仮実装：文字列から決定的ベクトルを作る（配線確認用）
class StubEmbeddingClient < EmbeddingClient
  DIM = 1024
  def embed(text, input_type: :document)
    rng = Random.new(text.to_s.chars.sum(&:ord))
    Array.new(DIM) { rng.rand(-1.0..1.0) }
  end
end
```

埋め込み手段が確定したら差す実装例（Bedrock / Cohere の場合）：

```ruby
# app/services/bedrock_embedding_client.rb
class BedrockEmbeddingClient < EmbeddingClient
  MODEL_ID = "cohere.embed-multilingual-v3"
  def embed(text, input_type: :document)
    client = Aws::BedrockRuntime::Client.new(region: "ap-northeast-1")
    body = {
      texts: [text],
      input_type: input_type == :query ? "search_query" : "search_document",
      embedding_types: ["float"]
    }.to_json
    resp = client.invoke_model(model_id: MODEL_ID, body: body)
    JSON.parse(resp.body.read)["embeddings"]["float"][0]
  end
end
```

### (d) 類似度計算＋Top3

```ruby
# app/services/manual_search_service.rb
class ManualSearchService
  def initialize(embedding_client: EmbeddingClient.default)
    @embedding_client = embedding_client
  end

  def search(query, top_k: 3)
    query_vec = @embedding_client.embed(query, input_type: :query)
    scored = Manual.where.not(embedding: nil).map do |manual|
      { manual: manual, score: cosine_similarity(query_vec, manual.embedding_vector) }
    end
    scored.sort_by { |h| -h[:score] }.first(top_k)
  end

  private

  def cosine_similarity(a, b)
    dot = a.zip(b).sum { |x, y| x * y }
    mag_a = Math.sqrt(a.sum { |x| x**2 })
    mag_b = Math.sqrt(b.sum { |x| x**2 })
    return 0.0 if mag_a.zero? || mag_b.zero?
    dot / (mag_a * mag_b)
  end
end
```

### (e) search エンドポイント

```ruby
# app/controllers/api/v1/manuals_controller.rb に追記
# GET /api/v1/manuals/search?query=...
def search
  query = params[:query].to_s.strip
  return render(json: { error: "query is required" }, status: :bad_request) if query.blank?

  results = ManualSearchService.new.search(query, top_k: 3)
  render json: results.map { |r|
    { id: r[:manual].id, title: r[:manual].title,
      description: r[:manual].description, similarity: r[:score].round(4) }
  }
end
```

```ruby
# config/routes.rb
namespace :api do
  namespace :v1 do
    resources :manuals do
      collection { get :search } # /api/v1/manuals/search
    end
  end
end
```

### (f) 埋め込み投入タスク

```ruby
# lib/tasks/embed.rake
namespace :manuals do
  task embed_all: :environment do
    client = EmbeddingClient.default
    Manual.find_each do |m|
      vec = client.embed(m.search_text, input_type: :document)
      m.update!(embedding: vec.to_json, embedded_at: Time.current)
      puts "embedded ##{m.id} #{m.title}"
    end
  end
end
```

### (g) 評価スクリプト

```ruby
# lib/tasks/eval.rake
namespace :search do
  task eval: :environment do
    cases = [
      { query: "部屋の清掃", expected: "ルームチェック" },
      { query: "部屋をきれいにしたい", expected: "ルームチェック" },
      { query: "洗濯する方法", expected: "洗濯機の使用方法" },
      { query: "洗剤はどこに入れる？", expected: "洗濯機の使用方法" },
      { query: "客室を確認したい", expected: "ルームチェック" }
    ]
    svc = ManualSearchService.new
    top1 = top3 = 0
    cases.each do |c|
      results = svc.search(c[:query], top_k: 3).map { |r| r[:manual].title }
      top1 += 1 if results.first == c[:expected]
      top3 += 1 if results.include?(c[:expected])
      puts "#{c[:query]} => #{results}"
    end
    puts "Top1: #{top1}/#{cases.size} / Top3: #{top3}/#{cases.size}"
  end
end
```

### 作業手順

| 順 | やること | 埋め込み確定を待つ? |
| --- | --- | --- |
| 1 | migration追加（embeddingカラム） | 不要 |
| 2 | `Manual#search_text` / `embedding_vector` | 不要 |
| 3 | `EmbeddingClient` + `StubEmbeddingClient` | 不要 |
| 4 | `ManualSearchService`（コサイン類似度） | 不要 |
| 5 | `search` エンドポイント + ルーティング | 不要 |
| 6 | 評価スクリプト | 不要 |
| 7 | Stubで配線確認（精度は無意味でOK） | 不要 |
| 8 | 埋め込み手段が確定 → 実装クラスを差し `embed_all` 実行 | ここだけ待つ |
| 9 | 評価スクリプトで本物のベースライン精度を測る | — |

1〜7は埋め込み手段を待たずに組める。8だけ確定待ちで、確定したら実装1クラス＋rake1発で完成。

### 注意点

- APIキー/認証情報は環境変数で管理（例：Claude は `ENV["ANTHROPIC_API_KEY"]`、Voyage は `ENV["VOYAGE_API_KEY"]`、Bedrock は AWS 認証情報）。コード直書き禁止、`.env` は `.gitignore` 済みを確認。
- `input_type` / `api_version` はモデルごとに異なる（例：Rerank は `api_version: 2`）。実装時に各モデルのドキュメントを確認。
- Stub のベクトルは意味を持たないので、手順7では精度の数字は見ない（配線が通ることだけ確認）。

---

# Phase 2：検索精度の改善（Phase 1 評価後）

Phase 1 で失敗パターンを分析し、以下を1つずつ追加して効果を数字で比較する。計画書の Phase 2 候補（Query Rewriting / Query Expansion / Multi Query Retrieval / Reranking / Embedding Model 変更）に対応。

## 7. 基本方針：既存ベクトル検索は温存し、前後で殴る

```
ユーザーのクエリ「部屋の清掃」
      ↓
【検索前】クエリ拡張（Claude on Bedrock）
   → 「客室清掃」「清掃手順」「ルームチェック」など3〜4個の言い換えを生成
      ↓
既存のベクトル検索（各クエリで候補を並列取得）
      ↓
候補をマージ（RRF）
      ↓
【検索後】リランク（Cohere Rerank 3.5 on Bedrock）
   → 元のクエリ意図で候補を再評価し並べ替え
      ↓
最終結果
```

「部屋の清掃」と「ルームチェック」がベクトル空間で遠いのが原因なら、クエリ側を「ルームチェック」に近い表現へ広げれば既存モデルのまま拾える。

## 8. 検索前：マルチクエリ拡張

- Claude on Bedrock で元クエリの言い換えを 3〜4個 生成（5個超は効果が頭打ち）。
- 各クエリで既存ベクトル検索を並列実行 → 追加レイテンシは実質「LLM生成1回分（数百ms）」。
- プロンプトは自由な言い換えより「同義語・略語展開・関連語の抽出」を明示指示した方が意図がぶれない。

## 9. 候補マージ：RRF

```
score(d) = Σ 1 / (k + rank(d))   （k は 60 が通例、まず60で開始）
```

順位ベースなのでクエリ間のスコアスケール差に強い。複数クエリで共通ヒットした候補が自然に上位へ。

## 10. 検索後：リランク（Cohere Rerank 3.5）

- 東京リージョンで In-Region 利用可能（AWS公式モデルカードで確認）。SageMaker不要、モデルアクセス許可のみで使える。
- `bedrock-runtime` の `invoke_model` に `query` と `documents` を渡すだけ。
- 料金：1000クエリあたり $2。1クエリ最大100ドキュメント。
- 制約：各ドキュメントは500トークンまで（超過で分割）→ マニュアルのチャンク設計に影響。

```python
import boto3, json
client = boto3.client("bedrock-runtime", region_name="ap-northeast-1")
resp = client.invoke_model(
    modelId="cohere.rerank-v3-5:0",
    body=json.dumps({
        "query": "部屋の清掃",
        "documents": [ "...候補マニュアルのテキスト..." ],
        "top_n": 5,
        "api_version": 2,
    }),
)
results = json.loads(resp["body"].read())["results"]
# results[i] = {"index": 元候補のindex, "relevance_score": 0.56...}
```

## 11. 多言語対応

- クエリ拡張のLLM段で、別言語クエリを日本語（マニュアルの言語）に寄せる言い換えも生成できる。
- ただし本質は Phase 1 で選ぶ埋め込みモデルの多言語性能に依存。Cohere Embed Multilingual v3 を選べば言語横断検索がそのまま効く。

## 12. 改善効果の比較（イメージ）

```
ベクトル検索のみ（Phase 1 ベースライン）  Top1: 65% / Top3: 78%
   ↓ Query Expansion 追加                  Top1: 76% / Top3: 89%
   ↓ Reranking 追加                        Top1: 84% / Top3: 93%
```

---

# 環境・ブロッカー

## 13. Bedrock 権限（最大のブロッカー）

Phase 2 のクエリ拡張・リランクは `bedrock:InvokeModel` が下りないと動かない。Phase 1 の埋め込みも同様。設計より先に確定させる。

- Claude / Cohere Rerank 3.5 / 埋め込みモデルの InvokeModel 権限
- Bedrock コンソールでの Cohere / Claude モデルアクセス有効化（モデルごとに別途必要）
- 東京リージョン（ap-northeast-1）でのモデル提供可否 → 主要モデルは確認済み

## 14. 埋め込み手段の未確定点

もらった API キーは Anthropic 直（Claude 用）で、Claude には埋め込み機能がない。埋め込みは別モデルが必要。選択肢は (1) AWS Bedrock 経由（Cohere/Titan、AWS前提）、(2) Anthropic 推奨の Voyage AI 等。Claude キー自体は Phase 2 のクエリ拡張で活用する。

---

## レビュー依頼

特にご意見いただきたい点：

1. 進め方（Phase 1 → 評価 → Phase 2）の粒度
2. Phase 1 の埋め込みモデル選定（Cohere Embed Multilingual v3 を推しています）
3. 埋め込み手段（AWS Bedrock か Voyage AI か）— ここだけ未確定なので相談したいです
