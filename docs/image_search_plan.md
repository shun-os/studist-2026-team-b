# 画像検索機能の実装方針

> **ステータス:** 設計ドラフト
> **最終更新:** 2026-08-19
> **関連ドキュメント:** `docs/idea-memo.md`（§3 技術検討「画像検索」）、`docs/teachme_biz_chatbot_vector_search_plan.md`（テキストのベクトル検索。本機能はこれに依存する）、`docs/ Image-Editing.md`（画像編集機能。担当は別だが技術方針は揃えている）

## 1. 概要

ユーザーが「わからない物体・機器」を写真に撮ってアップロードすると、関連するマニュアルが検索結果として返ってくる機能。

```text
ユーザー:
（洗濯機の柔軟剤投入口の写真を撮る）

システム:
関連するマニュアルはこちらです。

1. 洗濯機の使用方法
2. 洗濯機のお手入れ方法
```

マニュアル名や検索キーワードを知らない状態でも、**「これは何？」を写真で聞ける**のが狙い。

---

## 2. 背景・課題

`docs/idea-memo.md` の技術検討で挙がっていた案。

> 体験：わからない物体を写真に撮るとマニュアルが出てくる
> 実装：画像同士の類似度で検索／画像からテキストを抽出しそのテキストで検索
> 懸念：画像からの抽出は何かしらのAPIを使うと良さそう。既にあるものから取れば余計な選択肢は出にくい

現状、`teachme_biz_chatbot_vector_search_plan.md` で検討されているのはテキスト（自然文の質問）からの検索のみで、画像を起点にした検索経路は存在しない。

---

## 3. アプローチの比較

大きく2方式が考えられる。

### (a) 画像同士の類似度検索

撮影した写真とマニュアル内の画像（サムネイル・ステップ画像）を、それぞれ画像埋め込みモデルでベクトル化し、コサイン類似度で比較する。

```text
撮影した写真
    ↓
画像Embedding
    ↓
マニュアル内の画像Embedding群と類似度比較
    ↓
最も近いマニュアルを返す
```

- 長所: 見た目の近さを直接比較できる
- 短所: マニュアル画像すべてを事前に画像埋め込みしておく必要があり、インフラが新規に一式必要。画像埋め込みモデルの選定・検証も別途必要（テキストEmbeddingとは別モデル）

### (b) 画像→テキスト抽出→テキスト検索の再利用（推奨）

撮影した写真をマルチモーダルAIに渡し、「何が写っているか」を自然文やキーワードとして抽出する。そのテキストを、検索チームが実装するテキストベクトル検索（`ManualSearchService` 相当）にそのまま渡す。

```text
撮影した写真
    ↓
Claude（vision）で画像を説明文に変換
   例: 「洗濯機の柔軟剤投入口」
    ↓
既存のテキスト検索（ManualTextSearcher 経由）
    ↓
Top3のマニュアルを返す
```

- 長所: **新しい検索基盤を作らずに済む**。検索チームが実装するテキスト検索の資産（Embedding・類似度計算・評価の仕組み）をそのまま流用できる。画像編集機能（`docs/ Image-Editing.md`）で既にAnthropicのvision APIを直接使う方針を確定させているため、技術的にも一貫する
- 短所: 画像の理解がテキスト1文に圧縮されるため、視覚的なニュアンス（形・色の近さなど）は検索に反映されにくい

### 採用方針

**(b) を採用する。** 判断基準は実装コストではなく、**「わからない物を撮ればマニュアルに辿り着ける」というユーザー価値に、最短で・壊れにくい形で到達できるか**。(b)は検索チームが精度検証まで込みで作り込むテキスト検索資産をそのまま使えるため、画像検索側の実装バグとは独立して検索品質を安定させやすい。(a)は画像埋め込み基盤を新規に一式構築する必要があり、精度を作り込む前にまず「動く」状態に持っていくまでの時間が長くなり、ユーザーが機能に触れられるまでが遅れる。結果として実装コストの軽さと初期ユーザー価値への到達速度が一致したため(b)を選んでいるのであって、コストだけを理由に選んでいるわけではない点に注意（(a)の方がコストは軽いがユーザー価値への到達が遅い、という状況であれば(a)を優先していた）。まずは(b)で動くものを作り、精度が不十分な場合にのみ(a)の画像埋め込みを追加検討する。

---

## 4. 処理フロー（Phase 1）

```text
[Vue] 画像をアップロード（カメラ or ファイル選択）
        ↓ POST /api/v1/manuals/image_search
[Rails Controller]
        ↓ 画像を base64 化してプロンプトに埋め込む
[ImageDescriptionClient]  ← Anthropic Claude Messages API（vision入力）
        ↓ 画像の内容を検索クエリ用のテキストに変換
        例: 「洗濯機の柔軟剤投入口」「操作パネルのボタン」
[ManualTextSearcher]      ← Fallback/Vector実装を差し替え可能な形で呼び出す（§5参照）
        ↓ 類似度Top3を取得
[Rails] 類似度が閾値未満 → 「認識できませんでした」を返す／閾値以上 → 検索結果 + 抽出したテキスト（デバッグ・説明用）をJSONで返す
        ↓
[Vue] 通常時: 「この画像は『◯◯』と判断し、関連マニュアルを表示しています」と検索結果を表示
      低信頼度時: 「うまく認識できませんでした」+ 参考候補（あれば）を表示（§7）
```

画像編集機能（`docs/ Image-Editing.md` §1.5）と同様、AWS Bedrock/S3/Lambdaは使わず、Anthropic直APIとRailsプロセス内で完結させる。

---

## 5. 依存関係（重要）

当初案は検索チームの `ManualSearchService`（テキストベクトル検索）に直接依存する設計だったが、これには2つの問題がある。

- `ManualSearchService` という名前は、まだmainにマージされていないドラフト文書（検索チームの草案）から借りてきたもので、クラス名・メソッドシグネチャとも未確定
- 検索チームの実装が終わらないと、画像検索側は何も動かせない（単一障害点になっている）

そこで、**自前の抽象化インターフェースで包む**＋**他チーム非依存で動くフォールバック**を用意し、依存を「必須」から「あれば精度が上がる」に弱める。

### (a) 自前のインターフェースで検索チームの実装を包む（アダプタパターン）

`ManualSearchService` を直接呼ばず、画像検索機能が所有する小さいインターフェースを間に挟む。検索チームのクラス名・引数が変わっても、修正はアダプタ1ファイルだけで済む。

```ruby
# app/services/manual_text_searcher.rb
# 画像検索機能が「テキストで検索する」ために必要とする最小限の契約。
# 検索チームの実装が確定するまで、この形は画像検索側で決めてよい。
class ManualTextSearcher
  def search(query, top_k: 3)
    raise NotImplementedError
  end

  def self.default
    FallbackManualTextSearcher.new
  end
end

# app/services/vector_manual_text_searcher.rb
# 検索チームの ManualSearchService（実際のクラス名・シグネチャは要確認）を
# ManualTextSearcher のインターフェースに変換するだけの薄いラッパー
class VectorManualTextSearcher < ManualTextSearcher
  def search(query, top_k: 3)
    ManualSearchService.new.search(query, top_k: top_k) # 実際の呼び出し方は確認後に合わせる
  end
end
```

### (b) 他チーム非依存で動くフォールバック実装

検索チームの実装が間に合わなくてもPoCとして動くよう、ベクトル検索を使わず、Manual/Stepのタイトル・説明文への単純なキーワードマッチで代替する実装を用意する。

```ruby
# app/services/fallback_manual_text_searcher.rb
# ベクトル検索チームの実装を待たずに動く簡易版。
# 精度は粗いが「写真→テキスト→検索結果」のパイプライン全体をデモ・評価できる。
class FallbackManualTextSearcher < ManualTextSearcher
  def search(query, top_k: 3)
    keywords = query.split(/[\s、。]/).reject(&:blank?)
    Manual.all.map { |m|
      text = [m.title, m.description, *m.steps.map(&:title), *m.steps.map(&:description)].join("\n")
      score = keywords.count { |k| text.include?(k) }
      { manual: m, score: score }
    }.select { |r| r[:score] > 0 }
     .sort_by { |r| -r[:score] }
     .first(top_k)
  end
end
```

段階はこうなる。

```text
Stub（配線確認）
   ↓
Fallback（キーワードマッチ・自前で完結・いつでも動く）
   ↓
Vector（検索チームの本実装が来たら VectorManualTextSearcher に差し替え）
```

### (c) 検索チームに確認すべきインターフェース契約

早めに合意しておくべき項目。

- メソッド名・引数: `search(query, top_k:)` でよいか、クエリはStringか
- 返り値の形: `{manual:, score:}` のような配列か
- 前提条件: `embed_all` のようなバッチ処理が事前に走っている必要があるか、未実行時は空配列を返すのかエラーになるのか
- 名前空間・配置場所: `app/services/manual_search_service.rb` で確定か

### 画像→テキスト抽出部分

```ruby
# app/services/image_description_client.rb
class ImageDescriptionClient
  def describe(image_data)
    raise NotImplementedError
  end

  def self.default
    StubImageDescriptionClient.new
  end
end

# app/services/stub_image_description_client.rb
# 配線確認用：固定のテキストを返すだけ
class StubImageDescriptionClient < ImageDescriptionClient
  def describe(image_data)
    "洗濯機の柔軟剤投入口"
  end
end

# app/services/claude_image_description_client.rb
class ClaudeImageDescriptionClient < ImageDescriptionClient
  def describe(image_data)
    # Anthropic Messages API に画像を渡し、
    # 「これは何か」を検索クエリに適した短い日本語テキストで返させる
  end
end
```

```ruby
# app/controllers/api/v1/manuals_controller.rb に追記するイメージ
# POST /api/v1/manuals/image_search
def image_search
  description = ImageDescriptionClient.default.describe(params[:image].read)
  results = ManualTextSearcher.default.search(description, top_k: 3)
  render json: {
    extracted_text: description,
    results: results.map { |r| { id: r[:manual].id, title: r[:manual].title, similarity: r[:score] } }
  }
end
```

---

## 6. 精度検証方法

検索チームの評価方法（Top1/Top3 Accuracy）をそのまま踏襲する。

1. 評価用の写真セットを用意する（5〜10枚。実際にマニュアル化されている対象を撮影）
2. 各写真に「期待するマニュアル」を人力でラベル付けする（ground truth）
3. `ImageDescriptionClient` → `ManualTextSearcher`（まずは`FallbackManualTextSearcher`、検索チームの実装が来たら`VectorManualTextSearcher`）のパイプラインを通し、Top1/Top3 Accuracyを計測する
4. 失敗した場合、原因を「画像からのテキスト抽出が悪い」のか「テキスト検索自体の精度が悪い」のかで切り分ける（抽出結果 `extracted_text` をログに残しておくと切り分けやすい）

```ruby
# lib/tasks/image_search_eval.rake
namespace :image_search do
  task eval: :environment do
    cases = [
      { image: "spec/fixtures/washer_softener_slot.jpg", expected: "洗濯機の使用方法" },
      # ...
    ]
    description_client = ImageDescriptionClient.default
    search_service = ManualTextSearcher.default
    top1 = top3 = 0
    cases.each do |c|
      text = description_client.describe(File.read(c[:image]))
      results = search_service.search(text, top_k: 3).map { |r| r[:manual].title }
      top1 += 1 if results.first == c[:expected]
      top3 += 1 if results.include?(c[:expected])
      puts "#{c[:image]} => \"#{text}\" => #{results}"
    end
    puts "Top1: #{top1}/#{cases.size} / Top3: #{top3}/#{cases.size}"
  end
end
```

---

## 7. MVP（Phase 1）のスコープ

### 優先順位の考え方

スコープの取捨選択は「実装コストの軽重」ではなく「**ユーザーが機能を使った結果、迷わず/裏切られずにマニュアルへ辿り着けるか**」を基準に決める。特に、精度が出ない・曖昧なケースで**それっぽい間違った結果を自信満々に返す**ことは、ユーザーが誤った手順を実行しかねないため、機能自体を作り込むより優先度が高いリスクとして扱う。この観点から、実装コストが低い割にユーザー体験への影響が大きい項目（低信頼度時の正直な表示、軽量な撮影ガイド）は、コストの重い拡張（画像埋め込み検索、絞り込みUI）より先にMVPへ含める。

### 対応するもの

- 画像アップロード（カメラ or ファイル選択）
- Claude visionによる画像→テキスト抽出
- 既存/実装予定のテキスト検索への連携
- Top3のマニュアルを結果表示
- **低信頼度時の正直な表示**：類似度が閾値を下回る／抽出テキストが曖昧な場合は「うまく認識できませんでした」と伝え、無理にTop3を確信度高く見せない（誤った手順の実行を防ぐことを精度向上より優先する）
- **軽量な撮影のコツ表示**：アップロード画面に一言（例：「機器全体が写るように」「明るい場所で」）を静的テキストで表示するだけの最小版。UI改修コストはほぼゼロだが、抽出精度の底上げにユーザー体験へ直接効く
- Top1/Top3 Accuracyでの精度評価

### 最初は対応しないもの

- 画像同士の類似度検索（アプローチ(a)。新規基盤構築のコストが重く、(b)で価値検証してからでも遅くない）
- 複数物体が写っている場合の絞り込みUI（発生頻度と実装コストを評価セットで確認してから着手判断。曖昧なケースへの当面の対応は上記「低信頼度時の正直な表示」でカバーする）

---

## 8. 懸念点

- **検索チームの実装状況への依存は§5で緩和済み**：`FallbackManualTextSearcher`によりStub以上・検索チーム実装未満の精度でPoC全体を動かせる。ただし`VectorManualTextSearcher`へ差し替える際は§5(c)のインターフェース契約を検索チームと事前合意しておく必要がある
- **画像→テキスト変換で情報が失われる**：色・形の類似性はテキスト化すると失われやすい。抽出テキストの質が検索精度の上限を決める
- **曖昧な写真での精度**：同じような見た目の部品が複数のマニュアルにまたがる場合、テキスト抽出だけでは区別が難しい可能性がある（評価セットにこのケースを含めて検証する）
