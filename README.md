# team-b
動画からマニュアルを作る体験を起点に、作成後の画像編集とマニュアル更新を AI で補助する機能を検討・実装します。UI は Teachme Biz のデザイン・操作感に寄せます。

## 技術スタック

### フロントエンド

- Vue 3
- TypeScript
- Vue Router
- Vuetify 3
- Vite 7

マニュアル一覧・新規作成・詳細・編集画面を `src/views/` に置いています。マニュアル詳細ではブックマーク・グッジョブ・コメント機能が利用できます。

**スタジオ（動画→ステップ自動生成）**: 「作成」→「新規マニュアル作成」→「AIで作成」→「動画から作成」から動画をアップロードし、内容を記述して実行します。解析後は本家と同じく「切り出し位置の調整」→「AIからの提案」→マニュアル編集画面へ進みます（`POST /api/v1/studio/analyze`）。編集画面では表紙の下に全ステップが縦に並び、各ステップの動画区間をクリックで再生できます（音声あり）。「動画を編集」から区間削除・字幕編集モーダル（`StepVideoEditorModal`）、「画像を編集」からブラシ・テキスト・矢印・切り抜きなどの画像編集モーダル（`ImageEditorModal`）が開きます。

### バックエンド

- Ruby 4.0
- Rails 8.1（API）
- SQLite
- Puma
- rack-cors

マニュアル / ステップ / タグのモデルと `app/controllers/api/v1/manuals_controller.rb` で API を提供します。

動画解析は `app/services/video_step_generator.rb`（ffmpeg / ffprobe）と `app/controllers/api/v1/studio_controller.rb` で処理します。**ffmpeg のインストールが必要です**（`brew install ffmpeg`）。

スタジオのタイトル・キャプション自動生成には **Anthropic Claude API** を使用します。API キーは `.env` の `ANTHROPIC_API_KEY` にのみ設定し、サーバー側（Rails）から呼び出します。フロントエンドや Git には含めません。

動画内の発話内容に合わせたキャプション生成のため、ffmpeg で音声を抽出し **Whisper による文字起こし**（`scripts/transcribe-audio.mjs` / 任意で `OPENAI_API_KEY`）を行ったうえで、Claude に各ステップの文字起こしを渡して説明文を生成します。

AI検索はローカルの多言語Embeddingモデル `Xenova/multilingual-e5-small` で質問とマニュアルをベクトル化し、コサイン類似度だけで上位3件を返します。Claudeやキーワード順位ルールは使いません。APIキーなしでアプリを起動でき、モデル未取得時は最初の検索で自動取得します。取得できない環境では検索だけが利用不可となり、アプリの起動には影響しません。

### 検討中の画像編集 PoC

- Amazon S3（元画像・編集済み画像）
- Amazon Bedrock（Claude / Nova。画像理解と編集指示 JSON）
- AWS Lambda
- Sharp / SVG（矢印・文字・囲みの描画）

AI に完成画像を再生成させず、判断（Bedrock）と描画（Sharp）を分離する構成です。

### 検討中の補足情報 PoC

マニュアルの各ステップに対して、作業のコツ・注意点・ノウハウなどを AI が生成して表示する機能を検討中です。詳細は詰めています。

## 起動方法

```bash
nvm use            # Node 22（.nvmrc）。Node 24 では Vite が起動しない場合あり
bin/setup          # 初回
cp .env.example .env  # 初回。ANTHROPIC_API_KEY を設定（スタジオの AI 解析用）
npm run dev        # API とフロントを同時起動（推奨）
# または
bin/dev            # foreman 利用時
```

- フロント: http://localhost:3000（Vite）
- API: http://localhost:3001（Rails）

起動直後にログが出ます。表示されない場合は古いプロセスを停止してから再起動してください:

```bash
npm run dev
# うまくいかない場合
lsof -ti :3000 | xargs kill 2>/dev/null
lsof -ti :3001 | xargs kill 2>/dev/null
rm -f tmp/pids/server.pid
npm run dev
```

## Issue

| # | タイトル | 備考 |
|---|---------|------|
| 4 | Teachme Biz デザインへの寄せ | **先に着手**（#2, #3, #5 の前提） |
| 2 | 動画アップロードからステップ自動生成 | 新規作成 → AIで作成 → 動画から作成 |
| 3 | AI による画像・サムネイル自動編集 | |
| 5 | ベクトル検索チャットボット（マニュアル検索） | Phase 1: ベクトル検索のみ |

## ドキュメント

| ファイル | 内容 |
|---|---|
| `docs/meeting/pair_work_meeting_minutes_2026-08-18-13:00.md` | 2026/08/18 ペアワーク議事録 |
| `docs/ Image-Editing.md` | AI 画像自動編集の構成案 |
| `docs/teachme_biz_chatbot_vector_search_plan.md` | チャットボット／ベクトル検索の実装方針 |
