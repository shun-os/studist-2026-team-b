# AWSを用いたAI画像自動編集機能の構成案

> **ステータス:** 設計レビュー中（壁打ちでPoC方針を確定、詳細は §1.5）
> **担当:** 画像編集
> **最終更新:** 2026-08-19

## 1. 目的

マニュアル作成時に使用する画像に対して、AIが自動で以下のような編集を行う。

* 操作対象への矢印追加
* ボタンや重要箇所の囲み・ハイライト
* 「ここを押す」「柔軟剤を入れる」などの説明文字追加
* ステップ番号の追加
* 注意箇所の強調
* ユーザーによる編集後の再調整

単に「どこを強調すればよいか提案する」のではなく、**実際に編集済み画像を生成すること**を目的とする。

---

## 1.5. PoC実装方針（壁打ちで確定・2026-08-19）

以下2点、実装着手前の壁打ちで方針を確定した。§2以降の「推奨構成」はフルスケール構成（将来の参考）として残しつつ、**PoCでは下記の簡略構成を使う**。

### (a) スタックのズレ対応：Bedrock/S3/Lambda/Sharpを使わず、既存Railsプロセス内で完結させる

理由:

- **クレデンシャルの実態と合っていない。** チームが受け取っているAPIキーはAnthropic直（Claude用）で、Bedrock利用には別途IAM/モデルアクセス権限が必要（検索チームの計画書 `docs/teachme_biz_chatbot_search_improvement_plan.md` §13 で同じ理由が「最大のブロッカー」と明記されている）。Claude自体がMessages APIで画像入力（vision）に対応しているため、Bedrock経由にする必然性がない。
- **Sharpの代替はRuby側にある。** SharpはNode向けの libvips バインディング。Rubyには同じ libvips を使う `ruby-vips` があり、SVG合成・矢印/文字描画も同等にできる。Node製の別サービスを新たに立てる理由がない。
- **S3/Lambdaは現状のアプリ構成に存在しない。** 既存アプリは Active Storage（ローカルdisk、開発時はSQLite管理）のみ。Active Storageはサービス抽象化されているため（`config/storage.yml`）、将来S3にする場合も設定変更のみで済む。PoC段階でS3を新規に組む必要はない。呼び出し頻度・規模も小さいため、Lambdaも不要（Railsのリクエスト内で同期処理すれば十分。遅ければ後から `ActiveJob`（`:async` adapter、Redis不要）に逃がす）。

PoC構成:

```text
[Vue] 既存Stepの画像を選択 → 「AI編集」ボタン
        ↓ POST /api/v1/steps/:id/annotate
[Rails Controller]
        ↓ 画像を base64 化してプロンプトに埋め込む
[ImageAnnotationClient]  ← Anthropic Claude Messages API（vision入力）
        ↓ 「どこに何を」を固定スキーマのJSONで受け取る（座標は相対座標 0〜1 に統一）
[Rails] JSONバリデーション（相対座標が0〜1の範囲か、スキーマ通りか）
        ↓
[ruby-vips] SVGオーバーレイを生成 → 元画像に合成（日本語フォント注意点は §15「日本語が安定する」参照）
        ↓
[Active Storage] 編集後画像を保存（Stepの既存 image とは別に annotated_image として添付）
        ↓
[Vue] プレビュー表示 → ユーザー承認 → 確定
```

検索チームの `EmbeddingClient` / `StubEmbeddingClient`（`docs/teachme_biz_chatbot_search_improvement_plan.md` §6(c)）と同じ抽象化パターンを踏襲し、Anthropic呼び出しが確定していなくても配線だけ先に組める。

```ruby
# app/services/image_annotation_client.rb
class ImageAnnotationClient
  def annotate(image_data, title:, description:)
    raise NotImplementedError
  end

  def self.default
    StubImageAnnotationClient.new
  end
end

# app/services/stub_image_annotation_client.rb
# 配線確認用：固定の注釈JSONを返すだけ。精度検証には使わない（§1.5(b)のIoU評価はClaude実装で行う）
class StubImageAnnotationClient < ImageAnnotationClient
  def annotate(image_data, title:, description:)
    { annotations: [
      { type: "rectangle", x: 0.5, y: 0.3, width: 0.2, height: 0.15, label: title }
    ] }
  end
end

# app/services/claude_image_annotation_client.rb（本実装）
class ClaudeImageAnnotationClient < ImageAnnotationClient
  def annotate(image_data, title:, description:)
    # Anthropic Messages API に画像+プロンプトを渡し、
    # 相対座標(0-1)固定スキーマのJSONを返させる
  end
end
```

### (b) bbox精度の検証方法

VLMは「何が写っているか」の理解は強い一方、**正確な座標を出すのは苦手**なため、実装を積み上げる前に小さな評価セットで精度を測る。

1. **評価用データセットを作る（5〜10枚）**：実際に使う想定の画像（洗濯機操作など）に、人力で「正解の矢印/囲みの座標」をアノテーションしておく（ground truth）。検索チームの「query/expected をTop1/Top3で測る」評価の画像版。
2. **プロンプトで座標系を明確に固定**：原点=左上、x=横方向・y=縦方向、すべて0〜1の相対座標に統一（§15「編集可能」にあったピクセル座標の記述は本ドキュメントでも修正済み）。出力形式（bbox形式 / point形式）も1つに決め打ちする。
3. **定量指標で測る**：
   - 囲み(rectangle)：生成bboxと正解bboxの **IoU（Intersection over Union）**。閾値（例: IoU > 0.5）で合格/不合格を判定
   - 矢印・点：生成座標と正解座標の **ユークリッド距離**（正規化座標上）
4. **目視チェックも必ず併用**：定量指標が良くても「意味的に間違った場所（正しいボタンの隣を指している等）」はあり得るため、生成画像を人間が見て ○/△/× で判定するチェックリストも回す。
5. **失敗パターンを分類し、Rekognitionの要否を決める**：「対象物の誤認識」「座標系の解釈ミス」「重要箇所の見落とし」などにパターン分けし、精度不足なら §6 のRekognition（DetectText/DetectLabelsで物体候補を先に取得しClaudeに選ばせる形）を追加する判断材料にする。十分ならPhase2のRekognition追加はスキップする。

```ruby
# lib/tasks/annotate_eval.rake（検索チームの eval.rake と同じ形式）
namespace :annotate do
  task eval: :environment do
    cases = [
      { image: "spec/fixtures/washer_step3.jpg", expected_bbox: [0.55, 0.22, 0.22, 0.15] },
      # ...
    ]
    client = ClaudeImageAnnotationClient.new
    cases.each do |c|
      result = client.annotate(File.read(c[:image]), title: "...", description: "...")
      iou = calc_iou(result[:annotations].first, c[:expected_bbox])
      puts "#{c[:image]} => IoU: #{iou.round(2)}"
    end
  end
end
```

---

## 1.6. 技術スタック解説（メンター説明用）

§1.5のPoC構成で使う技術要素と、それぞれを選んだ理由。

### (1) 画像理解: Anthropic Claude API（Messages API, vision入力）

- 役割: 画像・タイトル・説明文を受け取り、「どこに何を追加すべきか」を判断して固定スキーマのJSONで返す
- ClaudeのMessages APIは画像をbase64で埋め込んで送信でき、テキストと同じリクエストで画像内容を理解できる（マルチモーダル対応）
- **AWS Bedrockを経由しない**：Bedrockは「AWS上で複数モデルを統一APIで呼べるサービス」だが、利用にはAWS側のモデルアクセス許可が別途必要。手元にあるのはAnthropic直のAPIキーなので、そのままAnthropicのエンドポイントを叩く方が権限待ちが発生しない（§1.5(a)参照）

### (2) 画像描画: ruby-vips（libvipsのRubyバインディング）

- 役割: Claudeが返したJSON（矢印・囲み・テキストの位置情報）をもとに、実際に画像へ描画する
- 当初案の Sharp（Node.js）は内部で **libvips** という画像処理ライブラリを使っている。Rubyには同じlibvipsを使う `ruby-vips` gemがあり、機能的にはほぼ等価（高速・省メモリ、SVG合成対応）
- 流れ: JSON → SVG文字列を組み立てる（`<rect>` `<line>`（矢印）`<text>` など）→ `Vips::Image#composite` で元画像に重ね合わせる
- Node側に別サービスを立てる必要がなく、**Rails単体（Ruby言語のみ）で完結**する

### (3) 座標系: 相対座標（0〜1）に統一

画像の幅・高さで正規化した座標系を使う。元画像の解像度が変わっても（サムネイル生成や将来のリサイズがあっても）同じJSONを使い回せるため。ピクセル座標だと画像サイズが変わるたびに再計算が必要になる。

### (4) データの保存: 既存の Active Storage

- 現行アプリはすでに `has_one_attached :thumbnail`（Manual）、`has_one_attached :image`（Step）でActive Storageを使用済み
- 編集済み画像もこの仕組みに乗せる（例: `Step`に`annotated_image`という添付を追加）
- 開発中はローカルdisk保存のままでよく、将来S3に切り替える場合も`config/storage.yml`の設定変更のみでよい（アプリコードの変更は不要）

### (5) 精度検証: IoU / ユークリッド距離

- 囲み(rectangle)の精度: 生成bboxと正解bboxの**IoU（重なり率）**
- 矢印・点の精度: 生成座標と正解座標の**ユークリッド距離**（正規化座標上）
- 検索チームが`Top1/Top3`精度をrakeタスクで測ったのと同じ発想で数値評価する（§1.5(b)参照）

### まとめ

「AIの判断（Claude）」と「実際の描画（ruby-vips）」を分離し、AWSサービスを一切使わずRailsアプリの中だけで完結させるのが技術面の核。メンターへの説明では「Sharp相当をRubyでも実現できるライブラリがある」「Bedrockを使わなくてもClaudeのvisionは直接呼べる」の2点が伝える価値の高いポイント。

---

## 2. 推奨構成（フルスケール構成・将来の参考）

```text
元画像
  ↓
Amazon S3
  ↓
Amazon Bedrock
Claude / Amazon Nova など
  ↓
画像内容を解析
  ↓
どこに何を追加するかJSONで出力
  ↓
AWS Lambda
  ↓
Sharp + SVG
  ↓
矢印・文字・囲みなどを画像に描画
  ↓
Amazon S3
  ↓
編集済み画像
  ↓
ユーザーが確認・修正
```

---

## 3. Amazon Bedrock

### 役割

画像を理解して、

* 何が写っているか
* このステップで重要なものは何か
* どこを強調すべきか
* どのような説明を書くべきか
* 矢印・囲み・文字のどれを使うべきか

を判断する。

ClaudeやAmazon Novaなどのマルチモーダルモデルを利用する。

### 入力例

```text
この画像は洗濯機の操作マニュアルの1ステップです。

ユーザーが次に操作すべき場所を特定してください。
必要であれば、矢印・囲み・説明文を追加してください。

画像そのものを生成するのではなく、
画像編集に必要な情報をJSONで返してください。
```

### 出力例

```json
{
  "annotations": [
    {
      "type": "rectangle",
      "x": 0.62,
      "y": 0.30,
      "width": 0.20,
      "height": 0.10,
      "label": "柔軟剤を入れる"
    },
    {
      "type": "arrow",
      "from": [0.35, 0.20],
      "to": [0.62, 0.34]
    }
  ]
}
```

座標を0〜1の相対座標にしておけば、画像サイズが変わっても扱いやすい。

---

## 4. Sharp

### Sharpとは

Node.jsで利用できる高速な画像処理ライブラリ。

AWS Lambda上でも利用できる。

### 担当する処理

* 文字描画
* 矢印描画
* 四角形・丸などの描画
* ハイライト
* 半透明オーバーレイ
* 画像合成
* リサイズ
* PNG/JPEG/WebP変換

AIに完成画像そのものを生成させるのではなく、

```text
AI
↓
編集指示JSON
↓
Sharp
↓
実際の画像編集
```

と分離する。

この方法なら、AI画像生成で起こりやすい

* 日本語文字が崩れる
* 元画像が微妙に変わる
* ボタンの形が変わる
* UIが勝手に生成される

といった問題を防げる。

---

## 5. SVGを利用した描画

SharpではSVGを画像に重ねることができる。

例えばAIから、

```json
{
  "type": "arrow",
  "from": [320, 120],
  "to": [490, 230]
}
```

という情報を受け取り、

```text
JSON
 ↓
SVG生成
 ↓
Sharp.composite()
 ↓
元画像と合成
```

とする。

SVGを使えば、

* 矢印
* 円
* 四角
* テキスト
* 吹き出し
* 半透明背景

などを自由に描画できる。

---

## 6. Amazon Rekognition

必要に応じてAmazon Rekognitionを追加する。

### DetectText

画像内の文字を検出する。

例えば、

```text
スタート
洗剤
柔軟剤
電源
設定
```

などの位置を検出する用途に使える。

### DetectLabels

画像内の物体などを検出する。

例えば、

```text
洗濯機
ボトル
ボタン
ディスプレイ
人物
```

など。

### Bedrockとの組み合わせ

```text
Bedrock
「柔軟剤投入口を強調したい」

        ＋

Rekognition
「この位置に文字・物体がある」

        ↓

強調位置を決定
```

という形で補助的に利用できる。

ただし、最初のプロトタイプでは必須ではない。

---

## 7. Bedrock Data Automation

Amazon Bedrock Data Automationでは、

* 画像
* 動画
* 音声
* ドキュメント

などから情報を抽出して構造化できる。

例えば、

```json
{
  "importantAreas": [],
  "operations": [],
  "warnings": [],
  "annotations": []
}
```

のような形でマニュアル作成に必要な情報を抽出する用途も考えられる。

ただし、今回の用途ではまず通常のBedrock APIを利用した方がシンプル。

---

## 8. 最小構成

最初のPoCでは以下だけでよい。

```text
S3
 ↓
Bedrock
 ↓
Lambda
 ↓
Sharp
 ↓
S3
```

### S3

元画像と編集済み画像を保存。

### Bedrock

画像を解析して編集内容を決定。

### Lambda

Bedrockの出力を受け取って画像編集処理を実行。

### Sharp

実際に矢印・文字・囲みなどを描画。

---

## 9. 処理フロー例

洗濯機のマニュアルの場合。

### 元画像

```text
洗濯機の柔軟剤投入口が写っている画像
```

### Bedrockに入力

```text
この画像は「柔軟剤を入れる」という操作ステップです。

初心者でも操作場所が分かるように、
必要な画像編集を考えてください。
```

### AI出力

```json
{
  "annotations": [
    {
      "type": "rectangle",
      "target": "softener_slot",
      "x": 0.55,
      "y": 0.22,
      "width": 0.22,
      "height": 0.15
    },
    {
      "type": "arrow",
      "from": [0.25, 0.30],
      "to": [0.58, 0.28]
    },
    {
      "type": "text",
      "x": 0.10,
      "y": 0.15,
      "text": "① 柔軟剤をここに入れます"
    }
  ]
}
```

### Lambda + Sharp

JSONを元に実際の画像へ描画する。

結果として、

```text
┌─────────────────────────┐
│ ① 柔軟剤をここに入れます  │
│            ─────→        │
│                  ┌────┐  │
│                  │投入口│  │
│                  └────┘  │
│                          │
│        洗濯機             │
└─────────────────────────┘
```

のような画像を生成する。

---

## 10. ユーザーによる再編集

最初から完全自動にする必要はない。

```text
AIが画像を自動編集
        ↓
ユーザーが確認
        ↓
必要なら修正指示
```

例えば、

```text
「矢印をもう少し右にして」

「文字を短くして」

「このボタンも囲って」

「強調を赤ではなく黄色にして」

「文字を画像の上側に移動して」
```

などの自然言語を再度Bedrockに渡す。

Bedrockは既存の編集JSONを変更する。

```text
ユーザー指示
 ↓
Bedrock
 ↓
編集JSON更新
 ↓
Sharp
 ↓
画像再生成
```

とすることで、生成AIを利用した画像エディタとして実装できる。

---

## 11. Teachme Bizへの組み込みイメージ

動画からマニュアルが生成された後、

```text
動画
 ↓
ステップ分割
 ↓
各ステップの画像生成
 ↓
タイトル・説明文生成
 ↓
AI画像編集
 ↓
完成マニュアル
```

という処理にする。

現在、

```text
動画
↓
ステップ生成
↓
ユーザーが画像を手作業で編集
```

となっている部分を、

```text
動画
↓
ステップ生成
↓
AIが画像を自動編集
↓
ユーザーが必要な部分だけ微調整
```

に変更する。

---

## 12. 機能例

AIが自動判断して以下を追加する。

```text
重要な操作対象
→ 四角で囲む

押す場所
→ 矢印を付ける

操作内容
→ 「ここを押す」

順番
→ 「①」「②」「③」

注意事項
→ 「注意：ここには入れない」

重要箇所
→ 半透明ハイライト
```

ユーザーは生成された画像をそのまま使うことも、手動で編集することもできる。

---

## 13. 技術構成案

```text
Frontend
Teachme Biz
   │
   │ 画像編集リクエスト
   ▼
Backend API
   │
   ├── S3
   │     └── 元画像保存
   │
   ├── Amazon Bedrock
   │     └── Claude / Nova
   │         └── 編集指示JSON生成
   │
   └── Lambda
         │
         └── Sharp
              │
              ├── SVG生成
              ├── 矢印描画
              ├── 文字描画
              ├── 囲み描画
              └── ハイライト
                    │
                    ▼
                   S3
                    │
                    ▼
             編集済み画像
```

---

## 14. 開発の優先順位

### Phase 1

最低限のPoC。

```text
画像
↓
Bedrock
↓
JSON
↓
Sharp
↓
矢印・文字・囲み付き画像
```

実装するもの：

* 矢印
* 四角形
* テキスト
* Bedrock画像解析
* S3保存

### Phase 2

編集精度向上。

* Rekognition DetectText
* 物体検出
* 注釈位置調整
* 文字と画像の重なり回避
* 複数候補生成

### Phase 3

ユーザーとの対話編集。

```text
「もう少し右」
「文字を小さく」
「これも囲って」
```

などの自然言語編集に対応。

### Phase 4

動画・マニュアル生成フローとの完全統合。

各ステップについて自動的に、

```text
タイトル
説明文
画像
画像内注釈
```

まで生成する。

---

## 15. この方式のメリット

### 元画像を壊さない

生成AIに画像を再生成させないため、元の写真・UIを保持できる。

### 日本語が安定する

Sharp/SVGによって通常の文字として描画できる。

> **注意（`ruby-vips`実装時）:** SVGの`<text>`はOSにインストールされたフォントを参照して描画するため、環境に日本語フォントが無いと文字化け（豆腐 `□□□`）になる。`font-family`に明示的に日本語対応フォント（例: Noto Sans JP）を指定し、開発環境・本番環境の両方にそのフォントが入っていることを確認する。

### 編集可能

注釈情報をJSONとして保存しておけば、

```json
{
  "type": "text",
  "text": "ここを押す",
  "x": 0.31,
  "y": 0.14
}
```

（座標系は §1.5 で統一した通り、画像サイズによらない相対座標 0〜1。ピクセル座標は使わない）

のように後から変更できる。

### AIモデルを変更できる

画像編集エンジンとAIを分離しているので、

```text
Claude
Nova
Gemini
GPT
```

などを比較・変更できる。

---

## 16. 推奨方針

今回の用途では、AI画像生成モデルに完成画像を直接作らせるより、

```text
AI
「何を、どこに、どう表示するか考える」

+

Sharp
「指示された内容を正確に描画する」
```

と責務を分離する構成が適している。

最初は、

```text
Amazon S3
+
Amazon Bedrock
+
AWS Lambda
+
Sharp / SVG
```

の4つでPoCを作る。

その後、位置特定の精度が不足する場合に、

```text
Amazon Rekognition
Bedrock Data Automation
```

などを追加する。

最終的には、

> **「動画からマニュアルを作るAI」から、「伝わるマニュアル画像まで自動で作るAI」へ拡張する**

という機能として実装できる。
