<script setup lang="ts">
import { ref, nextTick, computed, onBeforeUnmount } from 'vue'
import AiAtomIcon from '@/components/AiAtomIcon.vue'
import {
  searchByImage,
  fileToBase64,
  type ConversationTurn,
  type ImageSearchResult,
} from '@/api/imageSearch'
import { validateImageFile } from '@/utils/file'

interface ChatMessage {
  id: string
  role: 'user' | 'assistant'
  imagePreviewUrl?: string
  text?: string
  result?: ImageSearchResult
}

const messages = ref<ChatMessage[]>([])
const messagesRef = ref<HTMLElement | null>(null)
const hasMessages = computed(() => messages.value.length > 0)

const imagePreviewUrl = ref('')
const imageBase64 = ref('')
const imageMediaType = ref('')
const firstMessage = ref('')

const history = ref<ConversationTurn[]>([])
const inputText = ref('')
const sending = ref(false)
const awaitingReply = ref(false) // 直近の応答が clarify で、返信待ちかどうか
const finished = ref(false) // answer / unknown に到達したかどうか
const selectionError = ref('')

const uid = () => `${Date.now()}-${Math.random().toString(36).slice(2, 8)}`

const scrollToBottom = async () => {
  await nextTick()
  if (messagesRef.value) messagesRef.value.scrollTop = messagesRef.value.scrollHeight
}

const revokeImagePreviewUrl = () => {
  if (!imagePreviewUrl.value) return
  URL.revokeObjectURL(imagePreviewUrl.value)
  imagePreviewUrl.value = ''
}

const onFileSelected = async (e: Event) => {
  const target = e.target as HTMLInputElement
  const file = target.files?.[0]
  target.value = ''
  if (!file) return
  const validationError = validateImageFile(file)
  if (validationError) {
    selectionError.value = validationError
    return
  }
  selectionError.value = ''
  revokeImagePreviewUrl()
  imagePreviewUrl.value = URL.createObjectURL(file)
  const { base64, mediaType } = await fileToBase64(file)
  imageBase64.value = base64
  imageMediaType.value = mediaType
}

const errorResult = (e: unknown): ImageSearchResult => ({
  status: 'unknown',
  confidence: 'low',
  keywords: [],
  candidates: [],
  question: '',
  message: e instanceof Error ? e.message : '画像検索に失敗しました。',
})

const applyResult = (result: ImageSearchResult) => {
  messages.value.push({ id: uid(), role: 'assistant', result })
  awaitingReply.value = result.status === 'clarify'
  finished.value = result.status !== 'clarify'
}

const startSearch = async () => {
  if (!imageBase64.value || sending.value) return

  messages.value.push({
    id: uid(),
    role: 'user',
    imagePreviewUrl: imagePreviewUrl.value,
    text: firstMessage.value || undefined,
  })
  sending.value = true
  await scrollToBottom()

  try {
    const result = await searchByImage({
      imageBase64: imageBase64.value,
      imageMediaType: imageMediaType.value,
      firstMessage: firstMessage.value,
      history: [],
      message: '',
    })
    history.value = [{ role: 'assistant', text: JSON.stringify(result) }]
    applyResult(result)
  } catch (e) {
    applyResult(errorResult(e))
  } finally {
    sending.value = false
    await scrollToBottom()
  }
}

const sendReply = async () => {
  const text = inputText.value.trim()
  if (!text || sending.value) return

  messages.value.push({ id: uid(), role: 'user', text })
  inputText.value = ''
  sending.value = true
  await scrollToBottom()

  try {
    const result = await searchByImage({
      imageBase64: imageBase64.value,
      imageMediaType: imageMediaType.value,
      firstMessage: firstMessage.value,
      history: history.value,
      message: text,
    })
    history.value.push({ role: 'user', text })
    history.value.push({ role: 'assistant', text: JSON.stringify(result) })
    applyResult(result)
  } catch (e) {
    applyResult(errorResult(e))
  } finally {
    sending.value = false
    await scrollToBottom()
  }
}

const reset = () => {
  messages.value = []
  revokeImagePreviewUrl()
  imageBase64.value = ''
  imageMediaType.value = ''
  firstMessage.value = ''
  history.value = []
  inputText.value = ''
  awaitingReply.value = false
  finished.value = false
  selectionError.value = ''
}

onBeforeUnmount(revokeImagePreviewUrl)
</script>

<template>
  <div class="img-search" :class="{ 'img-search--active': hasMessages }">
    <!-- 初期画面（画像未選択時） -->
    <div v-if="!hasMessages" class="img-search__landing">
      <AiAtomIcon :size="72" class="img-search__landing-icon" />
      <p class="img-search__landing-text">
        写真をアップロードすると、関連しそうなマニュアルをご案内します。<br />
        <span class="img-search__landing-note"
          >（ダミー実装のため、検索基盤ではなくAIの推測で候補を出しています）</span
        >
      </p>

      <label class="img-search__file-button">
        <input type="file" accept="image/jpeg,image/png,image/webp" @change="onFileSelected" />
        画像を選択
      </label>

      <p v-if="selectionError" class="img-search__selection-error">{{ selectionError }}</p>

      <img v-if="imagePreviewUrl" :src="imagePreviewUrl" alt="" class="img-search__preview" />

      <input
        v-if="imagePreviewUrl"
        v-model="firstMessage"
        type="text"
        class="img-search__landing-input"
        placeholder="補足があれば入力（任意）"
        @keydown.enter.prevent="startSearch"
      />

      <button
        v-if="imagePreviewUrl"
        type="button"
        class="img-search__start-button"
        :disabled="sending"
        @click="startSearch"
      >
        調べる
      </button>

      <p class="img-search__landing-disclaimer">
        AIの回答は不正確な情報を表示することがあるため、必要に応じて公式資料やマニュアルをご確認ください。
      </p>
    </div>

    <!-- 会話画面 -->
    <template v-else>
      <div ref="messagesRef" class="img-search__messages">
        <template v-for="msg in messages" :key="msg.id">
          <!-- ユーザー -->
          <div v-if="msg.role === 'user'" class="img-search__row img-search__row--user">
            <div class="img-search__bubble img-search__bubble--user">
              <img v-if="msg.imagePreviewUrl" :src="msg.imagePreviewUrl" alt="" class="img-search__bubble-image" />
              <p v-if="msg.text">{{ msg.text }}</p>
            </div>
            <span class="img-search__avatar img-search__avatar--user">
              <v-icon icon="mdi-account" size="18" color="#94a3b8" />
            </span>
          </div>

          <!-- AI -->
          <div v-else class="img-search__row img-search__row--ai">
            <span class="img-search__avatar img-search__avatar--ai">
              <img src="/icon.png" alt="" width="28" height="28" />
            </span>

            <div class="img-search__bubble img-search__bubble--ai">
              <template v-if="msg.result?.status === 'answer'">
                <p v-if="msg.result.confidence === 'low'" class="img-search__low-confidence">
                  確信度が低い参考候補です。
                </p>
                <p class="img-search__message">{{ msg.result.message }}</p>
                <ul class="img-search__candidates">
                  <li v-for="(c, i) in msg.result.candidates" :key="i" class="img-search__candidate">
                    <router-link
                      v-if="c.manual_id != null"
                      :to="`/manuals/${c.manual_id}`"
                      class="img-search__candidate-title img-search__candidate-link"
                    >
                      {{ c.title }}
                    </router-link>
                    <p v-else class="img-search__candidate-title">{{ c.title }}</p>
                    <p class="img-search__candidate-reason">{{ c.reason }}</p>
                  </li>
                </ul>
              </template>

              <template v-else-if="msg.result?.status === 'clarify'">
                <p class="img-search__message">{{ msg.result.message }}</p>
                <p class="img-search__question">{{ msg.result.question }}</p>
              </template>

              <template v-else>
                <p class="img-search__message img-search__message--unknown">{{ msg.result?.message }}</p>
                <router-link to="/manuals" class="img-search__fallback-link">
                  <v-icon icon="mdi-book-open-page-variant-outline" size="14" />
                  マニュアル一覧から探す
                </router-link>
              </template>
            </div>
          </div>
        </template>

        <div v-if="sending" class="img-search__row img-search__row--ai">
          <span class="img-search__avatar img-search__avatar--ai">
            <img src="/icon.png" alt="" width="28" height="28" />
          </span>
          <div class="img-search__bubble img-search__bubble--ai img-search__typing">
            <span /><span /><span />
          </div>
        </div>
      </div>

      <!-- 入力欄 -->
      <div class="img-search__composer">
        <div v-if="awaitingReply" class="img-search__input-wrap">
          <textarea
            v-model="inputText"
            class="img-search__input"
            rows="1"
            placeholder="質問への回答を入力してください"
            @keydown.enter.exact.prevent="sendReply"
          />
          <button
            type="button"
            class="img-search__submit"
            :disabled="!inputText.trim() || sending"
            aria-label="送信"
            @click="sendReply"
          >
            <v-icon icon="mdi-arrow-up" size="18" color="white" />
          </button>
        </div>

        <button v-else-if="finished" type="button" class="img-search__reset" @click="reset">
          <v-icon icon="mdi-refresh" size="16" />
          別の画像で調べる
        </button>

        <p class="img-search__disclaimer">
          AIの回答は不正確な情報を表示することがあるため、必要に応じて公式資料やマニュアルをご確認ください。
        </p>
      </div>
    </template>
  </div>
</template>

<style scoped>
.img-search {
  height: calc(100vh - var(--tmb-header-height));
  background: #f0f2f5;
}

.img-search--active {
  display: flex;
  flex-direction: column;
}

.img-search__landing {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  min-height: 100%;
  padding: 40px 24px;
  text-align: center;
}

.img-search__landing-icon {
  margin-bottom: 20px;
}

.img-search__landing-text {
  margin: 0 0 20px;
  font-size: 15px;
  line-height: 1.6;
  color: var(--tmb-text);
}

.img-search__landing-note {
  font-size: 12px;
  color: var(--tmb-text-muted);
}

.img-search__file-button {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  padding: 12px 24px;
  border: 2px solid var(--tmb-blue);
  border-radius: var(--tmb-radius-md);
  background: var(--tmb-surface);
  color: var(--tmb-blue);
  font-size: 14px;
  font-weight: 600;
  cursor: pointer;
  margin-bottom: 16px;
}

.img-search__file-button input {
  display: none;
}

.img-search__selection-error {
  margin: 10px 0 0;
  color: #b91c1c;
  font-size: 13px;
}

.img-search__preview {
  max-width: 280px;
  max-height: 200px;
  border-radius: var(--tmb-radius-md);
  box-shadow: var(--tmb-shadow-sm);
  margin-bottom: 16px;
}

.img-search__landing-input {
  width: 100%;
  max-width: 480px;
  height: 44px;
  padding: 0 16px;
  margin-bottom: 16px;
  border: 1px solid var(--tmb-border);
  border-radius: var(--tmb-radius-md);
  background: var(--tmb-surface);
  font-size: 14px;
  font-family: inherit;
  color: var(--tmb-text);
  outline: none;
}

.img-search__landing-input:focus {
  border-color: var(--tmb-blue);
}

.img-search__start-button {
  padding: 10px 32px;
  margin-bottom: 16px;
  border: none;
  border-radius: var(--tmb-radius-pill);
  background: var(--tmb-navy);
  color: #fff;
  font-size: 14px;
  font-weight: 600;
  cursor: pointer;
}

.img-search__start-button:disabled {
  opacity: 0.5;
  cursor: default;
}

.img-search__landing-disclaimer {
  max-width: 520px;
  margin: 0;
  font-size: 11px;
  line-height: 1.7;
  color: var(--tmb-text-muted);
}

.img-search__messages {
  flex: 1;
  overflow-y: auto;
  padding: 32px 24px 24px;
}

.img-search__row {
  display: flex;
  align-items: flex-start;
  gap: 12px;
  max-width: 820px;
  margin: 0 auto 20px;
}

.img-search__row--user {
  justify-content: flex-end;
}

.img-search__row--ai {
  justify-content: flex-start;
}

.img-search__avatar {
  flex-shrink: 0;
  width: 36px;
  height: 36px;
  border-radius: 50%;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  overflow: hidden;
}

.img-search__avatar--user {
  background: #e2e8f0;
  order: 2;
}

.img-search__avatar--ai {
  background: var(--tmb-navy);
  padding: 4px;
}

.img-search__avatar--ai img {
  border-radius: 50%;
}

.img-search__bubble {
  max-width: 72%;
  padding: 14px 18px;
  border-radius: 12px;
  font-size: 14px;
  line-height: 1.7;
  color: var(--tmb-text);
}

.img-search__bubble--user {
  background: var(--tmb-surface);
  border: 1px solid var(--tmb-border-light);
  box-shadow: var(--tmb-shadow-sm);
}

.img-search__bubble--user p {
  margin: 8px 0 0;
}

.img-search__bubble-image {
  max-width: 200px;
  max-height: 160px;
  border-radius: var(--tmb-radius-sm);
  display: block;
}

.img-search__bubble--ai {
  background: var(--tmb-surface);
  border: 1px solid var(--tmb-border-light);
  box-shadow: var(--tmb-shadow-sm);
  padding: 18px 20px;
  flex: 1;
  max-width: 640px;
}

.img-search__message {
  margin: 0 0 8px;
}

.img-search__message--unknown {
  margin: 0 0 12px;
}

.img-search__fallback-link {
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

.img-search__fallback-link:hover {
  background: var(--tmb-table-header-bg);
  color: var(--tmb-text);
}

.img-search__low-confidence {
  margin: 0 0 8px;
  font-size: 12px;
  font-weight: 600;
  color: #b45309;
}

.img-search__question {
  margin: 0;
  font-weight: 600;
}

.img-search__candidates {
  list-style: none;
  margin: 8px 0 0;
  padding: 0;
  display: flex;
  flex-direction: column;
  gap: 10px;
}

.img-search__candidate {
  padding: 10px 12px;
  border: 1px solid var(--tmb-border-light);
  border-radius: var(--tmb-radius-sm);
  background: var(--tmb-table-header-bg);
}

.img-search__candidate-title {
  margin: 0 0 4px;
  font-weight: 600;
}

.img-search__candidate-link {
  color: var(--tmb-blue);
  text-decoration: underline;
  text-underline-offset: 2px;
}

.img-search__candidate-reason {
  margin: 0;
  font-size: 12px;
  color: var(--tmb-text-secondary);
}

.img-search__typing {
  display: flex;
  align-items: center;
  gap: 5px;
  padding: 16px 20px;
}

.img-search__typing span {
  width: 7px;
  height: 7px;
  border-radius: 50%;
  background: var(--tmb-text-muted);
  animation: img-search-typing 1.2s infinite ease-in-out;
}

.img-search__typing span:nth-child(2) {
  animation-delay: 0.15s;
}

.img-search__typing span:nth-child(3) {
  animation-delay: 0.3s;
}

@keyframes img-search-typing {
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

.img-search__composer {
  flex-shrink: 0;
  padding: 16px 24px 20px;
  background: #f0f2f5;
  border-top: 1px solid var(--tmb-border-light);
}

.img-search__input-wrap {
  position: relative;
  max-width: 820px;
  margin: 0 auto;
}

.img-search__input {
  width: 100%;
  min-height: 48px;
  max-height: 120px;
  padding: 12px 52px 12px 16px;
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

.img-search__input:focus {
  border-color: var(--tmb-blue);
}

.img-search__submit {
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
}

.img-search__submit:not(:disabled) {
  background: var(--tmb-navy);
}

.img-search__submit:disabled {
  opacity: 0.5;
  cursor: default;
}

.img-search__reset {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 6px;
  max-width: 820px;
  width: 100%;
  margin: 0 auto;
  padding: 10px 14px;
  border: 1px solid var(--tmb-border);
  border-radius: var(--tmb-radius-pill);
  background: var(--tmb-surface);
  font-size: 13px;
  color: var(--tmb-text-secondary);
  cursor: pointer;
}

.img-search__reset:hover {
  background: var(--tmb-table-header-bg);
  color: var(--tmb-text);
}

.img-search__disclaimer {
  max-width: 820px;
  margin: 10px auto 0;
  font-size: 11px;
  line-height: 1.7;
  color: var(--tmb-text-muted);
  text-align: center;
}
</style>
