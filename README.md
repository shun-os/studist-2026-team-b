# team-b
動画からマニュアルを作る体験を起点に、作成後の画像編集とマニュアル更新を AI で補助する機能を検討・実装します。

## 技術スタック

### フロントエンド

- Vue 3
- TypeScript
- Vue Router
- Vuetify 3
- Vite 7

マニュアル一覧・新規作成・詳細・編集画面を `src/views/` に置いています。

### バックエンド

- Ruby 4.0
- Rails 8.1（API）
- SQLite
- Puma
- rack-cors

マニュアル / ステップ / タグのモデルと `app/controllers/api/v1/manuals_controller.rb` で API を提供します。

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
lsof -ti :3000,:3001 | xargs kill 2>/dev/null
rm -f tmp/pids/server.pid
npm run dev
```

## ドキュメント

| ファイル | 内容 |
|---|---|
| `docs/meeting/pair_work_meeting_minutes_2026-08-18-13:00.md` | 2026/08/18 ペアワーク議事録 |
| `docs/ Image-Editing.md` | AI 画像自動編集の構成案 |
