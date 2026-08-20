<script setup lang="ts">
import { ref, nextTick, computed, onBeforeUnmount } from 'vue'
import { useRouter } from 'vue-router'
import AiAtomIcon from '@/components/AiAtomIcon.vue'
import { getManuals, type ManualSummary } from '@/api/manuals'
import { chatSearch } from '@/api/chatSearch'
import {
  searchByImage,
  fileToBase64,
  type ImageSearchResult,
  type ConversationTurn,
} from '@/api/imageSearch'
import { validateImageFile } from '@/utils/file'

interface StructuredField {
  label: string
  value: string
}

interface StructuredAnswer {
  referenceDate: string
  intro: string
  fields: StructuredField[]
  stepsTitle: string
  steps: string[]
}

interface ChatMessage {
  id: string
  role: 'user' | 'assistant'
  text?: string
  notFound?: boolean
  structured?: StructuredAnswer
  imagePreviewUrl?: string
  imageResult?: ImageSearchResult
  matchedManuals?: ManualSummary[]
}

interface ImageSearchConversation {
  imageBase64: string
  imageMediaType: string
  history: ConversationTurn[]
}

const router = useRouter()
const query = ref('')
const sending = ref(false)
const messages = ref<ChatMessage[]>([])
const messagesRef = ref<HTMLElement | null>(null)
const manuals = ref<ManualSummary[]>([])
const imageConversation = ref<ImageSearchConversation | null>(null)
const imagePreviewUrls = new Set<string>()

const hasMessages = computed(() => messages.value.length > 0)

const scrollToBottom = async () => {
  await nextTick()
  if (messagesRef.value) {
    messagesRef.value.scrollTop = messagesRef.value.scrollHeight
  }
}

const uid = () => `${Date.now()}-${Math.random().toString(36).slice(2, 8)}`

const buildStructuredFromManual = (manual: ManualSummary): StructuredAnswer => {
  const date = new Date(manual.updated_at).toISOString().slice(0, 10)
  return {
    referenceDate: date,
    intro: `${manual.title}について説明します。`,
    fields: [
      { label: '概要', value: manual.description || '説明は登録されていません。' },
      { label: 'フォルダ', value: manual.tags[0]?.name ?? '未分類' },
      { label: 'ステップ数', value: `${manual.step_count}件` },
    ],
    stepsTitle: 'マニュアルの内容',
    steps: ['下の検索結果からマニュアルを開くと、手順の詳細を確認できます。'],
  }
}

const generateReply = async (text: string): Promise<Omit<ChatMessage, 'id' | 'role'>> => {
  try {
    const result = await chatSearch(text)
    if (result.status === 'answer' && result.manual_id != null) {
      const matched = manuals.value.find((m) => m.id === result.manual_id)
      if (matched) {
        return { structured: buildStructuredFromManual(matched), matchedManuals: [matched] }
      }
    }
    return { notFound: true, text: result.message || '申し訳ありません。該当する情報が見つかりませんでした。' }
  } catch (e) {
    return {
      notFound: true,
      text: e instanceof Error ? e.message : '検索に失敗しました。',
    }
  }
}

const continueImageSearch = async (text: string) => {
  const conv = imageConversation.value
  if (!conv) return

  try {
    const result = await searchByImage({
      imageBase64: conv.imageBase64,
      imageMediaType: conv.imageMediaType,
      firstMessage: '',
      history: conv.history,
      message: text,
    })
    messages.value.push({ id: uid(), role: 'assistant', imageResult: result })
    if (result.status === 'clarify') {
      conv.history.push({ role: 'user', text })
      conv.history.push({ role: 'assistant', text: JSON.stringify(result) })
    } else {
      imageConversation.value = null
    }
  } catch (e) {
    messages.value.push({
      id: uid(),
      role: 'assistant',
      notFound: true,
      text: e instanceof Error ? e.message : '画像検索に失敗しました。',
    })
    imageConversation.value = null
  }
}

const submit = async () => {
  const text = query.value.trim()
  if (!text || sending.value) return

  messages.value.push({ id: uid(), role: 'user', text })
  query.value = ''
  sending.value = true
  await scrollToBottom()

  if (imageConversation.value) {
    await continueImageSearch(text)
  } else {
    const reply = await generateReply(text)
    messages.value.push({ id: uid(), role: 'assistant', ...reply })
  }

  sending.value = false
  await scrollToBottom()
}

const onFileSelected = async (e: Event) => {
  const target = e.target as HTMLInputElement
  const file = target.files?.[0]
  target.value = ''
  if (!file || sending.value) return

  const validationError = validateImageFile(file)
  if (validationError) {
    messages.value.push({ id: uid(), role: 'assistant', notFound: true, text: validationError })
    await scrollToBottom()
    return
  }

  const { base64, mediaType } = await fileToBase64(file)
  const previewUrl = URL.createObjectURL(file)
  imagePreviewUrls.add(previewUrl)

  messages.value.push({ id: uid(), role: 'user', imagePreviewUrl: previewUrl })
  sending.value = true
  await scrollToBottom()

  try {
    const result = await searchByImage({
      imageBase64: base64,
      imageMediaType: mediaType,
      firstMessage: '',
      history: [],
      message: '',
    })
    messages.value.push({ id: uid(), role: 'assistant', imageResult: result })
    imageConversation.value =
      result.status === 'clarify'
        ? { imageBase64: base64, imageMediaType: mediaType, history: [{ role: 'assistant', text: JSON.stringify(result) }] }
        : null
  } catch (e) {
    messages.value.push({
      id: uid(),
      role: 'assistant',
      notFound: true,
      text: e instanceof Error ? e.message : '画像検索に失敗しました。',
    })
    imageConversation.value = null
  } finally {
    sending.value = false
    await scrollToBottom()
  }
}

const askAnother = () => {
  query.value = ''
  nextTick(() => {
    const el = document.querySelector<HTMLTextAreaElement>('.ai-chat__input')
    el?.focus()
  })
}

const openManual = (id: number) => {
  router.push(`/manuals/${id}`)
}

const formatManualUpdatedAt = (updatedAt: string) => {
  const date = new Date(updatedAt)
  if (Number.isNaN(date.getTime())) return ''
  return `最終更新: ${date.toISOString().slice(0, 10)}`
}

const init = async () => {
  try {
    manuals.value = await getManuals()
  } catch {
    manuals.value = []
  }
}

init()

onBeforeUnmount(() => {
  imagePreviewUrls.forEach((url) => URL.revokeObjectURL(url))
  imagePreviewUrls.clear()
})

</script>

<template>
  <div class="ai-chat" :class="{ 'ai-chat--active': hasMessages }">
    <!-- 初期画面（未入力時） -->
    <div v-if="!hasMessages" class="ai-chat__landing">
      <AiAtomIcon :size="72" class="ai-chat__landing-icon" />
      <p class="ai-chat__landing-text">マニュアルを調べて、ご質問にお答えします。</p>

      <div class="ai-chat__landing-input-wrap">
        <label
          class="ai-chat__attach-button"
          aria-label="画像をアップロードして調べる"
          title="画像をアップロードして調べる"
        >
          <input type="file" accept="image/jpeg,image/png,image/webp" @change="onFileSelected" />
          <v-icon icon="mdi-image-outline" size="18" color="#64748b" />
        </label>
        <input
          v-model="query"
          type="text"
          class="ai-chat__landing-input"
          placeholder="例：店舗のオープン準備チェックリストを教えて"
          @keydown.enter.prevent="submit"
        />
        <button
          type="button"
          class="ai-chat__landing-submit"
          :disabled="!query.trim() || sending"
          aria-label="送信"
          @click="submit"
        >
          <v-icon icon="mdi-arrow-up" size="18" color="white" />
        </button>
      </div>

      <p class="ai-chat__search-hint">
        <v-icon icon="mdi-image-outline" size="15" />
        左の画像アイコンから写真をアップロードして、関連するマニュアルも検索できます。
      </p>

      <p class="ai-chat__landing-disclaimer">
        AIの回答は不正確な情報を表示することがあるため、必要に応じて公式資料やマニュアルをご確認ください。
      </p>
    </div>

    <!-- 会話画面 -->
    <template v-else>
      <div ref="messagesRef" class="ai-chat__messages">
      <template v-for="msg in messages" :key="msg.id">
        <!-- ユーザー -->
        <div v-if="msg.role === 'user'" class="ai-chat__row ai-chat__row--user">
          <div class="ai-chat__bubble ai-chat__bubble--user">
            <img
              v-if="msg.imagePreviewUrl"
              :src="msg.imagePreviewUrl"
              alt=""
              class="ai-chat__bubble-image"
            />
            <template v-else>{{ msg.text }}</template>
          </div>
          <span class="ai-chat__avatar ai-chat__avatar--user">
            <v-icon icon="mdi-account" size="18" color="#94a3b8" />
          </span>
        </div>

        <!-- AI -->
        <div v-else class="ai-chat__row ai-chat__row--ai">
          <span class="ai-chat__avatar ai-chat__avatar--ai">
            <img src="/icon.png" alt="" width="28" height="28" />
          </span>

          <div class="ai-chat__bubble ai-chat__bubble--ai">
            <!-- 見つからない -->
            <template v-if="msg.notFound">
              <p class="ai-chat__not-found">{{ msg.text }}</p>
              <router-link to="/manuals" class="ai-chat__fallback-link">
                <v-icon icon="mdi-book-open-page-variant-outline" size="14" />
                マニュアル一覧から探す
              </router-link>
            </template>

            <!-- 画像検索の結果 -->
            <template v-else-if="msg.imageResult">
              <template v-if="msg.imageResult.status === 'answer'">
                <p v-if="msg.imageResult.confidence === 'low'" class="ai-chat__low-confidence">
                  確信度が低い参考候補です。
                </p>
                <p class="ai-chat__message">{{ msg.imageResult.message }}</p>
                <ul class="ai-chat__candidates">
                  <li v-for="(c, i) in msg.imageResult.candidates" :key="i" class="ai-chat__candidate">
                    <button
                      v-if="c.manual_id != null"
                      type="button"
                      class="ai-chat__candidate-title ai-chat__candidate-link"
                      @click="openManual(c.manual_id)"
                    >
                      {{ c.title }}
                    </button>
                    <p v-else class="ai-chat__candidate-title">{{ c.title }}</p>
                    <p class="ai-chat__candidate-reason">{{ c.reason }}</p>
                  </li>
                </ul>
              </template>
              <template v-else-if="msg.imageResult.status === 'clarify'">
                <p class="ai-chat__message">{{ msg.imageResult.message }}</p>
                <p class="ai-chat__question">{{ msg.imageResult.question }}</p>
              </template>
              <template v-else>
                <p class="ai-chat__message ai-chat__message--unknown">{{ msg.imageResult.message }}</p>
              </template>
            </template>

            <!-- 構造化回答 -->
            <template v-else-if="msg.structured">
              <p class="ai-chat__ref-note">
                参考情報は {{ msg.structured.referenceDate }} 時点のものを含みます
                {{ msg.structured.intro }}
              </p>

              <dl class="ai-chat__fields">
                <div v-for="field in msg.structured.fields" :key="field.label" class="ai-chat__field">
                  <dt>{{ field.label }}</dt>
                  <dd>{{ field.value }}</dd>
                </div>
              </dl>

              <div class="ai-chat__steps">
                <p class="ai-chat__steps-title">{{ msg.structured.stepsTitle }}:</p>
                <ol>
                  <li v-for="(step, i) in msg.structured.steps" :key="i">{{ step }}</li>
                </ol>
              </div>

              <section v-if="msg.matchedManuals?.length" class="ai-chat__manual-results">
                <button
                  v-for="manual in msg.matchedManuals"
                  :key="manual.id"
                  type="button"
                  class="ai-chat__manual-card"
                  @click="openManual(manual.id)"
                >
                  <span class="ai-chat__manual-thumb">
                    <img v-if="manual.thumbnail_url" :src="manual.thumbnail_url" :alt="manual.title" />
                    <v-icon v-else icon="mdi-file-image-outline" size="24" />
                  </span>
                  <span class="ai-chat__manual-content">
                    <span class="ai-chat__manual-title">{{ manual.title }}</span>
                    <span class="ai-chat__manual-updated">{{ formatManualUpdatedAt(manual.updated_at) }}</span>
                  </span>
                </button>
              </section>

              <button type="button" class="ai-chat__another" @click="askAnother">
                <v-icon icon="mdi-refresh" size="16" />
                別の質問をする
              </button>
            </template>
          </div>
        </div>
      </template>

      <div v-if="sending" class="ai-chat__row ai-chat__row--ai">
        <span class="ai-chat__avatar ai-chat__avatar--ai">
          <img src="/icon.png" alt="" width="28" height="28" />
        </span>
        <div class="ai-chat__bubble ai-chat__bubble--ai ai-chat__typing">
          <span /><span /><span />
        </div>
      </div>
      </div>

      <!-- 入力欄 -->
      <div class="ai-chat__composer">
        <div class="ai-chat__input-wrap">
          <label
            class="ai-chat__attach-button ai-chat__attach-button--composer"
            aria-label="画像をアップロードして調べる"
            title="画像をアップロードして調べる"
          >
            <input type="file" accept="image/jpeg,image/png,image/webp" @change="onFileSelected" />
            <v-icon icon="mdi-image-outline" size="18" color="#64748b" />
          </label>
          <textarea
            v-model="query"
            class="ai-chat__input"
            rows="1"
            :placeholder="imageConversation ? '質問への回答を入力してください' : '追加の質問を入力してください'"
            @keydown.enter.exact.prevent="submit"
          />
          <button
            type="button"
            class="ai-chat__submit"
            :disabled="!query.trim() || sending"
            aria-label="送信"
            @click="submit"
          >
            <v-icon icon="mdi-arrow-up" size="18" color="white" />
          </button>
        </div>
        <p class="ai-chat__disclaimer">
          AIの回答は不正確な情報を表示することがあるため、必要に応じて公式資料やマニュアルをご確認ください。
        </p>
      </div>
    </template>
  </div>
</template>

<style scoped>
.ai-chat {
  height: calc(100vh - var(--tmb-header-height));
  background: #f0f2f5;
}

.ai-chat--active {
  display: flex;
  flex-direction: column;
}

/* 初期画面 */
.ai-chat__landing {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  min-height: 100%;
  padding: 40px 24px;
  text-align: center;
}

.ai-chat__landing-icon {
  margin-bottom: 20px;
}

.ai-chat__landing-text {
  margin: 0 0 28px;
  font-size: 15px;
  line-height: 1.6;
  color: var(--tmb-text);
}

.ai-chat__landing-input-wrap {
  position: relative;
  width: 100%;
  max-width: 640px;
  margin-bottom: 16px;
}

.ai-chat__landing-input {
  width: 100%;
  height: 52px;
  padding: 0 52px 0 48px;
  border: 2px solid var(--tmb-blue);
  border-radius: var(--tmb-radius-md);
  background: var(--tmb-surface);
  font-size: 14px;
  font-family: inherit;
  color: var(--tmb-text);
  outline: none;
  box-shadow: var(--tmb-shadow-sm);
}

.ai-chat__landing-input::placeholder {
  color: var(--tmb-text-muted);
}

.ai-chat__landing-input:focus {
  box-shadow: 0 0 0 3px var(--tmb-blue-soft);
}

.ai-chat__landing-submit {
  position: absolute;
  right: 10px;
  top: 50%;
  transform: translateY(-50%);
  width: 32px;
  height: 32px;
  border: none;
  border-radius: 50%;
  background: var(--tmb-blue);
  cursor: pointer;
  display: flex;
  align-items: center;
  justify-content: center;
  transition: opacity var(--tmb-duration) var(--tmb-ease);
}

.ai-chat__landing-submit:disabled {
  background: #cbd5e1;
  cursor: default;
}

.ai-chat__attach-button {
  position: absolute;
  left: 10px;
  top: 50%;
  transform: translateY(-50%);
  width: 32px;
  height: 32px;
  border: none;
  border-radius: 50%;
  background: transparent;
  cursor: pointer;
  display: flex;
  align-items: center;
  justify-content: center;
  transition: background var(--tmb-duration) var(--tmb-ease);
}

.ai-chat__attach-button:hover {
  background: var(--tmb-table-header-bg);
}

.ai-chat__attach-button input {
  display: none;
}

.ai-chat__attach-button--composer {
  left: 8px;
  top: auto;
  bottom: 8px;
  transform: none;
}

.ai-chat__landing-disclaimer {
  max-width: 520px;
  margin: 0;
  font-size: 11px;
  line-height: 1.7;
  color: var(--tmb-text-muted);
}

.ai-chat__search-hint {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  max-width: 520px;
  margin: 0 0 10px;
  font-size: 12px;
  line-height: 1.6;
  color: var(--tmb-text-secondary);
}

.ai-chat__messages {
  flex: 1;
  overflow-y: auto;
  padding: 32px 24px 24px;
}

.ai-chat__row {
  display: flex;
  align-items: flex-start;
  gap: 12px;
  max-width: 820px;
  margin: 0 auto 20px;
}

.ai-chat__row--user {
  justify-content: flex-end;
}

.ai-chat__row--ai {
  justify-content: flex-start;
}

.ai-chat__avatar {
  flex-shrink: 0;
  width: 36px;
  height: 36px;
  border-radius: 50%;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  overflow: hidden;
}

.ai-chat__avatar--user {
  background: #e2e8f0;
  order: 2;
}

.ai-chat__avatar--ai {
  background: var(--tmb-navy);
  padding: 4px;
}

.ai-chat__avatar--ai img {
  border-radius: 50%;
}

.ai-chat__bubble {
  max-width: 72%;
  padding: 14px 18px;
  border-radius: 12px;
  font-size: 14px;
  line-height: 1.7;
  color: var(--tmb-text);
}

.ai-chat__bubble--user {
  background: var(--tmb-surface);
  border: 1px solid var(--tmb-border-light);
  box-shadow: var(--tmb-shadow-sm);
}

.ai-chat__bubble--ai {
  background: var(--tmb-surface);
  border: 1px solid var(--tmb-border-light);
  box-shadow: var(--tmb-shadow-sm);
  padding: 18px 20px;
  flex: 1;
  max-width: 640px;
}

.ai-chat__not-found {
  margin: 0 0 12px;
}

.ai-chat__fallback-link {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  padding: 8px 14px;
  border: 1px solid var(--tmb-border);
  border-radius: var(--tmb-radius-pill);
  background: var(--tmb-surface);
  font-size: 13px;
  color: var(--tmb-text-secondary);
  text-decoration: none;
  transition: background var(--tmb-duration) var(--tmb-ease);
}

.ai-chat__fallback-link:hover {
  background: var(--tmb-table-header-bg);
  color: var(--tmb-text);
}

.ai-chat__bubble-image {
  max-width: 200px;
  max-height: 160px;
  border-radius: var(--tmb-radius-sm);
  display: block;
}

.ai-chat__message {
  margin: 0 0 8px;
}

.ai-chat__message--unknown {
  margin: 0;
}

.ai-chat__low-confidence {
  margin: 0 0 8px;
  font-size: 12px;
  font-weight: 600;
  color: #b45309;
}

.ai-chat__question {
  margin: 0;
  font-weight: 600;
}

.ai-chat__candidates {
  list-style: none;
  margin: 8px 0 0;
  padding: 0;
  display: flex;
  flex-direction: column;
  gap: 10px;
}

.ai-chat__candidate {
  padding: 10px 12px;
  border: 1px solid var(--tmb-border-light);
  border-radius: var(--tmb-radius-sm);
  background: var(--tmb-table-header-bg);
}

.ai-chat__candidate-title {
  margin: 0 0 4px;
  font-weight: 600;
}

.ai-chat__candidate-link {
  padding: 0;
  border: 0;
  background: transparent;
  color: var(--tmb-blue);
  font: inherit;
  cursor: pointer;
  text-decoration: underline;
  text-underline-offset: 2px;
}

.ai-chat__candidate-reason {
  margin: 0;
  font-size: 12px;
  color: var(--tmb-text-secondary);
}

.ai-chat__ref-note {
  margin: 0 0 16px;
  font-size: 14px;
  line-height: 1.7;
  color: var(--tmb-text);
}

.ai-chat__fields {
  margin: 0 0 16px;
}

.ai-chat__field {
  display: grid;
  grid-template-columns: 100px 1fr;
  gap: 8px 16px;
  margin-bottom: 8px;
  font-size: 14px;
  line-height: 1.6;
}

.ai-chat__field dt {
  font-weight: 600;
  color: var(--tmb-text);
}

.ai-chat__field dd {
  margin: 0;
  color: var(--tmb-text);
}

.ai-chat__steps-title {
  margin: 0 0 8px;
  font-size: 14px;
  font-weight: 600;
}

.ai-chat__steps ol {
  margin: 0 0 16px;
  padding-left: 20px;
  font-size: 14px;
  line-height: 1.8;
}

.ai-chat__steps li {
  margin-bottom: 4px;
}

.ai-chat__manual-results {
  margin: 18px 0 0;
}

.ai-chat__manual-card {
  display: flex;
  align-items: center;
  width: 100%;
  gap: 10px;
  padding: 9px 11px;
  margin-top: 7px;
  border: 1px solid #dce1e7;
  border-radius: 7px;
  background: var(--tmb-surface);
  color: inherit;
  font: inherit;
  text-align: left;
  cursor: pointer;
  transition: border-color var(--tmb-duration) var(--tmb-ease),
    box-shadow var(--tmb-duration) var(--tmb-ease), background var(--tmb-duration) var(--tmb-ease);
}

.ai-chat__manual-card:hover {
  border-color: #aeb9c8;
  background: #fafbfd;
  box-shadow: var(--tmb-shadow-sm);
}

.ai-chat__manual-card:focus-visible {
  outline: 3px solid var(--tmb-blue-soft);
  outline-offset: 2px;
}

.ai-chat__manual-thumb {
  display: flex;
  flex: 0 0 auto;
  align-items: center;
  justify-content: center;
  width: 36px;
  height: 36px;
  overflow: hidden;
  border-radius: 3px;
  background: var(--tmb-table-header-bg);
  color: var(--tmb-text-muted);
}

.ai-chat__manual-thumb img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}

.ai-chat__manual-content {
  display: flex;
  min-width: 0;
  flex: 1;
  flex-direction: column;
  gap: 2px;
}

.ai-chat__manual-title {
  overflow: hidden;
  color: var(--tmb-text);
  font-size: 13px;
  font-weight: 600;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.ai-chat__manual-updated {
  color: var(--tmb-text-secondary);
  font-size: 11px;
}

.ai-chat__another {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  padding: 8px 14px;
  border: 1px solid var(--tmb-border);
  border-radius: var(--tmb-radius-pill);
  background: var(--tmb-surface);
  font-size: 13px;
  color: var(--tmb-text-secondary);
  cursor: pointer;
  transition: background var(--tmb-duration) var(--tmb-ease);
}

.ai-chat__another:hover {
  background: var(--tmb-table-header-bg);
  color: var(--tmb-text);
}

.ai-chat__typing {
  display: flex;
  align-items: center;
  gap: 5px;
  padding: 16px 20px;
}

.ai-chat__typing span {
  width: 7px;
  height: 7px;
  border-radius: 50%;
  background: var(--tmb-text-muted);
  animation: typing 1.2s infinite ease-in-out;
}

.ai-chat__typing span:nth-child(2) {
  animation-delay: 0.15s;
}

.ai-chat__typing span:nth-child(3) {
  animation-delay: 0.3s;
}

@keyframes typing {
  0%,
  80%,
  100% {
    opacity: 0.3;
    transform: scale(0.85);
  }
  40% {
    opacity: 1;
    transform: scale(1);
  }
}

.ai-chat__composer {
  flex-shrink: 0;
  padding: 16px 24px 20px;
  background: #f0f2f5;
  border-top: 1px solid var(--tmb-border-light);
}

.ai-chat__input-wrap {
  position: relative;
  max-width: 820px;
  margin: 0 auto;
}

.ai-chat__input {
  width: 100%;
  min-height: 48px;
  max-height: 120px;
  padding: 12px 52px 12px 48px;
  border: 1px solid var(--tmb-border);
  border-radius: var(--tmb-radius-md);
  background: var(--tmb-surface);
  font-size: 14px;
  font-family: inherit;
  color: var(--tmb-text);
  line-height: 1.5;
  resize: none;
  outline: none;
  box-shadow: var(--tmb-shadow-sm);
}

.ai-chat__input::placeholder {
  color: var(--tmb-text-muted);
}

.ai-chat__input:focus {
  border-color: var(--tmb-blue);
}

.ai-chat__submit {
  position: absolute;
  right: 8px;
  bottom: 8px;
  width: 32px;
  height: 32px;
  border: none;
  border-radius: 50%;
  background: #cbd5e1;
  cursor: pointer;
  display: flex;
  align-items: center;
  justify-content: center;
  transition: background var(--tmb-duration) var(--tmb-ease);
}

.ai-chat__submit:not(:disabled) {
  background: var(--tmb-navy);
}

.ai-chat__submit:disabled {
  opacity: 0.5;
  cursor: default;
}

.ai-chat__disclaimer {
  max-width: 820px;
  margin: 10px auto 0;
  font-size: 11px;
  line-height: 1.7;
  color: var(--tmb-text-muted);
  text-align: center;
}
</style>
