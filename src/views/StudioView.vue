<script setup lang="ts">
import { ref, computed, onMounted, onUnmounted, watch } from 'vue'
import { useRouter } from 'vue-router'
import AiAtomIcon from '@/components/AiAtomIcon.vue'
import StudioStepVideo from '@/components/StudioStepVideo.vue'
import {
  analyzeVideo,
  saveStudioManual,
  getStudioHistory,
  addStudioHistory,
  type GeneratedStep,
  type StudioAnalysisResult,
  type StudioHistoryItem,
} from '@/api/studio'

type ViewPhase = 'welcome' | 'analyzing' | 'preview' | 'saving'

const router = useRouter()

const phase = ref<ViewPhase>('welcome')
const prompt = ref('')
const selectedFile = ref<File | null>(null)
const dragOver = ref(false)
const errorMessage = ref('')
const history = ref<StudioHistoryItem[]>([])
const sidebarOpen = ref(true)

const analysis = ref<StudioAnalysisResult | null>(null)
const editableTitle = ref('')
const editableDescription = ref('')
const editableSteps = ref<GeneratedStep[]>([])
const videoObjectUrl = ref<string | null>(null)
const aiWarning = ref('')

const fileInputRef = ref<HTMLInputElement | null>(null)

const hasHistory = computed(() => history.value.length > 0)
const canSubmitPrompt = computed(() => prompt.value.trim().length > 0 && phase.value === 'welcome')
const canAnalyze = computed(
  () => !!selectedFile.value && phase.value !== 'analyzing' && phase.value !== 'saving',
)

const formatDuration = (seconds: number) => {
  const minutes = Math.floor(seconds / 60)
  const remain = Math.floor(seconds % 60)
  return `${minutes}:${String(remain).padStart(2, '0')}`
}

const formatTimeRange = (start: number, end: number) =>
  `${formatDuration(start)} 〜 ${formatDuration(end)}`

const resetToWelcome = () => {
  phase.value = 'welcome'
  prompt.value = ''
  selectedFile.value = null
  errorMessage.value = ''
  aiWarning.value = ''
  analysis.value = null
  editableTitle.value = ''
  editableDescription.value = ''
  editableSteps.value = []
}

const revokeVideoUrl = () => {
  if (videoObjectUrl.value) {
    URL.revokeObjectURL(videoObjectUrl.value)
    videoObjectUrl.value = null
  }
}

watch(selectedFile, (file) => {
  revokeVideoUrl()
  if (file) {
    videoObjectUrl.value = URL.createObjectURL(file)
  }
})

onUnmounted(() => {
  revokeVideoUrl()
})

const onFileSelected = (file: File | null) => {
  if (!file) return
  if (!file.type.startsWith('video/')) {
    errorMessage.value = '動画ファイルを選択してください（MP4, MOV など）'
    return
  }
  errorMessage.value = ''
  selectedFile.value = file
}

const onInputChange = (event: Event) => {
  const input = event.target as HTMLInputElement
  onFileSelected(input.files?.[0] ?? null)
}

const onDrop = (event: DragEvent) => {
  dragOver.value = false
  const file = event.dataTransfer?.files?.[0]
  onFileSelected(file ?? null)
}

const runAnalysis = async () => {
  if (!selectedFile.value) {
    errorMessage.value = '動画ファイルを選択してください'
    return
  }

  phase.value = 'analyzing'
  errorMessage.value = ''

  try {
    const result = await analyzeVideo(selectedFile.value, prompt.value)
    analysis.value = result
    editableTitle.value = result.title
    editableDescription.value = result.description
    editableSteps.value = result.steps.map((step) => ({ ...step }))
    aiWarning.value = result.ai_warning ?? ''
    phase.value = 'preview'
  } catch (error) {
    phase.value = 'welcome'
    errorMessage.value = error instanceof Error ? error.message : '動画の解析に失敗しました'
  }
}

const onPromptKeydown = (event: KeyboardEvent) => {
  if ((event.metaKey || event.ctrlKey) && event.key === 'Enter' && selectedFile.value) {
    event.preventDefault()
    runAnalysis()
  }
}

const saveManual = async () => {
  if (!editableSteps.value.length) return

  phase.value = 'saving'
  errorMessage.value = ''

  try {
    const { id } = await saveStudioManual({
      title: editableTitle.value.trim() || '動画から作成したマニュアル',
      description: editableDescription.value,
      steps: editableSteps.value,
    })

    const historyItem: StudioHistoryItem = {
      id: `${Date.now()}`,
      title: editableTitle.value,
      createdAt: new Date().toISOString(),
      stepCount: editableSteps.value.length,
      manualId: id,
    }
    addStudioHistory(historyItem)
    history.value = getStudioHistory()

    router.push(`/manuals/${id}/edit`)
  } catch (error) {
    phase.value = 'preview'
    errorMessage.value = error instanceof Error ? error.message : 'マニュアルの保存に失敗しました'
  }
}

const openHistoryItem = (item: StudioHistoryItem) => {
  if (item.manualId) {
    router.push(`/manuals/${item.manualId}/edit`)
  }
}

onMounted(() => {
  history.value = getStudioHistory()
})
</script>

<template>
  <div class="studio">
    <aside class="studio__sidebar" :class="{ collapsed: !sidebarOpen }">
      <div class="studio__sidebar-head">
        <span class="studio__sidebar-title">スタジオ</span>
        <button
          type="button"
          class="studio__icon-btn"
          aria-label="サイドバーを切り替え"
          @click="sidebarOpen = !sidebarOpen"
        >
          <v-icon icon="mdi-menu" size="20" />
        </button>
      </div>

      <button type="button" class="studio__new-chat" @click="resetToWelcome">
        <v-icon icon="mdi-plus" size="18" />
        チャットを新規作成
      </button>

      <div class="studio__history">
        <h2 class="studio__history-title">履歴</h2>
        <p v-if="!hasHistory" class="studio__history-empty">まだチャットがありません</p>
        <ul v-else class="studio__history-list">
          <li v-for="item in history" :key="item.id">
            <button type="button" class="studio__history-item" @click="openHistoryItem(item)">
              <span class="studio__history-item-title">{{ item.title }}</span>
              <span class="studio__history-item-meta">{{ item.stepCount }}ステップ</span>
            </button>
          </li>
        </ul>
      </div>
    </aside>

    <main class="studio__main">
      <div v-if="phase === 'welcome' || phase === 'analyzing'" class="studio__welcome">
        <h1 class="studio__heading">さあ、はじめましょう</h1>

        <div class="studio__prompt-wrap">
          <textarea
            v-model="prompt"
            class="studio__prompt"
            rows="3"
            placeholder="どのようなマニュアルを作成しましょうか？"
            :disabled="phase === 'analyzing'"
            @keydown="onPromptKeydown"
          />
          <div class="studio__prompt-actions">
            <span class="studio__shortcut">⌘+Enterで送信</span>
            <button
              type="button"
              class="studio__send-btn"
              :disabled="!canSubmitPrompt && !canAnalyze"
              @click="runAnalysis"
            >
              <v-icon icon="mdi-arrow-up" size="18" />
            </button>
          </div>
        </div>

        <p class="studio__disclaimer">
          自動作成されたマニュアルは不正確な場合があります。必ず内容をご確認ください。
        </p>

        <div
          class="studio__dropzone"
          :class="{ 'is-dragover': dragOver, 'has-file': !!selectedFile }"
          @dragover.prevent="dragOver = true"
          @dragleave.prevent="dragOver = false"
          @drop.prevent="onDrop"
        >
          <template v-if="phase === 'analyzing'">
            <div class="studio__analyzing">
              <v-progress-circular indeterminate color="primary" size="40" width="3" />
              <p class="studio__analyzing-title">動画を解析しています…</p>
              <p class="studio__analyzing-desc">
                音声の文字起こしとシーン検出を行い、ステップに自動分割しています
              </p>
            </div>
          </template>

          <template v-else>
            <h2 class="studio__dropzone-title">動画/書類をアップロード</h2>
            <p class="studio__dropzone-desc">
              ファイルをドラッグ＆ドロップ、または選択してください
            </p>
            <p class="studio__dropzone-help">対応ファイルについてはヘルプページをご確認ください。</p>

            <p v-if="selectedFile" class="studio__selected-file">
              <v-icon icon="mdi-video-outline" size="18" />
              {{ selectedFile.name }}
            </p>

            <input
              ref="fileInputRef"
              type="file"
              accept="video/*"
              class="studio__file-input"
              @change="onInputChange"
            />

            <button type="button" class="studio__select-btn" @click="fileInputRef?.click()">
              <v-icon icon="mdi-tray-arrow-up" size="18" />
              ファイルを選択
            </button>

            <button
              v-if="selectedFile"
              type="button"
              class="studio__analyze-btn"
              @click="runAnalysis"
            >
              動画を解析してステップを生成
            </button>
          </template>
        </div>

        <p v-if="errorMessage" class="studio__error">{{ errorMessage }}</p>
      </div>

      <div v-else class="studio__preview">
        <header class="studio__preview-head">
          <div>
            <p class="studio__preview-label">
              <AiAtomIcon :size="18" />
              自動生成プレビュー
            </p>
            <p v-if="analysis" class="studio__preview-meta">
              動画の長さ: {{ formatDuration(analysis.duration) }} /
              {{ editableSteps.length }}ステップ
              <span v-if="analysis.ai_enhanced" class="studio__ai-badge">AI解析済み</span>
            </p>
            <p v-if="aiWarning" class="studio__ai-warning">{{ aiWarning }}</p>
          </div>
          <div class="studio__preview-actions">
            <button type="button" class="studio__ghost-btn" @click="resetToWelcome">
              やり直す
            </button>
            <button
              type="button"
              class="studio__primary-btn"
              :disabled="phase === 'saving'"
              @click="saveManual"
            >
              <v-progress-circular
                v-if="phase === 'saving'"
                indeterminate
                size="16"
                width="2"
                color="white"
              />
              <span v-else>マニュアルとして保存</span>
            </button>
          </div>
        </header>

        <div class="studio__form">
          <label class="studio__field">
            <span>タイトル</span>
            <input v-model="editableTitle" type="text" class="studio__input" />
          </label>
          <label class="studio__field">
            <span>説明</span>
            <textarea v-model="editableDescription" rows="3" class="studio__textarea" />
          </label>
        </div>

        <ol class="studio__steps">
          <li v-for="step in editableSteps" :key="step.position" class="studio__step">
            <div class="studio__step-thumb">
              <StudioStepVideo
                v-if="videoObjectUrl"
                :src="videoObjectUrl"
                :start-time="step.start_time"
                :end-time="step.end_time"
                :poster="step.thumbnail_base64"
              />
              <img v-else :src="step.thumbnail_base64" :alt="`ステップ ${step.position}`" />
              <span class="studio__step-time">{{ formatTimeRange(step.start_time, step.end_time) }}</span>
            </div>
            <div class="studio__step-body">
              <label class="studio__field">
                <span>ステップ {{ step.position }}</span>
                <input v-model="step.title" type="text" class="studio__input" />
              </label>
              <label class="studio__field">
                <span>説明</span>
                <textarea v-model="step.description" rows="3" class="studio__textarea" />
              </label>
            </div>
          </li>
        </ol>

        <p v-if="errorMessage" class="studio__error">{{ errorMessage }}</p>
      </div>
    </main>
  </div>
</template>

<style scoped>
.studio {
  display: flex;
  min-height: 100vh;
  background: #f7f9fc;
}

.studio__sidebar {
  width: 260px;
  flex-shrink: 0;
  display: flex;
  flex-direction: column;
  gap: 16px;
  padding: 20px 16px;
  background: #eef3f8;
  border-right: 1px solid #dde5ee;
  transition: width 0.2s ease;
}

.studio__sidebar.collapsed {
  width: 72px;
}

.studio__sidebar.collapsed .studio__sidebar-title,
.studio__sidebar.collapsed .studio__new-chat span,
.studio__sidebar.collapsed .studio__history {
  display: none;
}

.studio__sidebar-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
}

.studio__sidebar-title {
  font-size: 18px;
  font-weight: 700;
  color: #1f2937;
}

.studio__icon-btn {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  width: 32px;
  height: 32px;
  border: none;
  border-radius: 8px;
  background: transparent;
  cursor: pointer;
  color: #64748b;
}

.studio__icon-btn:hover {
  background: rgba(255, 255, 255, 0.7);
}

.studio__new-chat {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  gap: 8px;
  width: 100%;
  height: 40px;
  border: none;
  border-radius: 10px;
  background: #2563eb;
  color: #fff;
  font-size: 14px;
  font-weight: 600;
  cursor: pointer;
}

.studio__new-chat:hover {
  background: #1d4ed8;
}

.studio__history-title {
  margin: 0 0 8px;
  font-size: 13px;
  font-weight: 700;
  color: #64748b;
}

.studio__history-empty {
  margin: 0;
  font-size: 13px;
  color: #94a3b8;
}

.studio__history-list {
  list-style: none;
  margin: 0;
  padding: 0;
  display: flex;
  flex-direction: column;
  gap: 4px;
}

.studio__history-item {
  width: 100%;
  padding: 10px 12px;
  border: none;
  border-radius: 8px;
  background: transparent;
  text-align: left;
  cursor: pointer;
}

.studio__history-item:hover {
  background: rgba(255, 255, 255, 0.75);
}

.studio__history-item-title {
  display: block;
  font-size: 13px;
  font-weight: 500;
  color: #1f2937;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.studio__history-item-meta {
  display: block;
  margin-top: 2px;
  font-size: 11px;
  color: #94a3b8;
}

.studio__main {
  flex: 1;
  overflow: auto;
  padding: 48px 24px;
}

.studio__welcome,
.studio__preview {
  max-width: 760px;
  margin: 0 auto;
}

.studio__heading {
  margin: 0 0 28px;
  font-size: 34px;
  font-weight: 500;
  color: #cbd5e1;
  text-align: center;
}

.studio__prompt-wrap {
  position: relative;
  border: 1px solid #dbe4ef;
  border-radius: 16px;
  background: #fff;
  box-shadow: 0 8px 24px rgba(15, 23, 42, 0.04);
}

.studio__prompt {
  width: 100%;
  min-height: 110px;
  padding: 18px 18px 52px;
  border: none;
  resize: vertical;
  font-size: 15px;
  line-height: 1.6;
  color: #1f2937;
  background: transparent;
  outline: none;
}

.studio__prompt::placeholder {
  color: #94a3b8;
}

.studio__prompt-actions {
  position: absolute;
  right: 14px;
  bottom: 12px;
  display: flex;
  align-items: center;
  gap: 10px;
}

.studio__shortcut {
  font-size: 12px;
  color: #94a3b8;
}

.studio__send-btn {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  width: 34px;
  height: 34px;
  border: none;
  border-radius: 999px;
  background: #2563eb;
  color: #fff;
  cursor: pointer;
}

.studio__send-btn:disabled {
  opacity: 0.45;
  cursor: not-allowed;
}

.studio__disclaimer {
  margin: 12px 0 28px;
  text-align: center;
  font-size: 12px;
  color: #94a3b8;
}

.studio__dropzone {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 10px;
  padding: 36px 24px;
  border: 1.5px dashed #cbd5e1;
  border-radius: 16px;
  background: #fff;
  text-align: center;
}

.studio__dropzone.is-dragover {
  border-color: #2563eb;
  background: #eff6ff;
}

.studio__dropzone.has-file {
  border-style: solid;
}

.studio__dropzone-title {
  margin: 0;
  font-size: 18px;
  font-weight: 600;
  color: #334155;
}

.studio__dropzone-desc,
.studio__dropzone-help {
  margin: 0;
  font-size: 13px;
  color: #94a3b8;
}

.studio__selected-file {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  margin: 8px 0 0;
  padding: 8px 12px;
  border-radius: 8px;
  background: #f1f5f9;
  font-size: 13px;
  color: #334155;
}

.studio__file-input {
  display: none;
}

.studio__select-btn,
.studio__analyze-btn,
.studio__ghost-btn,
.studio__primary-btn {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  gap: 8px;
  height: 40px;
  padding: 0 18px;
  border-radius: 10px;
  font-size: 14px;
  font-weight: 600;
  cursor: pointer;
}

.studio__select-btn {
  margin-top: 8px;
  border: 1px solid #bfdbfe;
  background: #eff6ff;
  color: #2563eb;
}

.studio__analyze-btn {
  border: none;
  background: #2563eb;
  color: #fff;
}

.studio__analyzing {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 10px;
  padding: 12px 0;
}

.studio__analyzing-title {
  margin: 8px 0 0;
  font-size: 16px;
  font-weight: 600;
  color: #334155;
}

.studio__analyzing-desc {
  margin: 0;
  font-size: 13px;
  color: #94a3b8;
}

.studio__preview-head {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 16px;
  margin-bottom: 24px;
}

.studio__preview-label {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  margin: 0;
  font-size: 14px;
  font-weight: 600;
  color: #6366f1;
}

.studio__preview-meta {
  margin: 6px 0 0;
  font-size: 13px;
  color: #94a3b8;
}

.studio__ai-badge {
  display: inline-flex;
  align-items: center;
  margin-left: 8px;
  padding: 2px 8px;
  border-radius: 999px;
  background: #eef2ff;
  color: #4f46e5;
  font-size: 11px;
  font-weight: 600;
}

.studio__ai-warning {
  margin: 8px 0 0;
  font-size: 12px;
  color: #b45309;
}

.studio__preview-actions {
  display: flex;
  gap: 10px;
  flex-shrink: 0;
}

.studio__ghost-btn {
  border: 1px solid #dbe4ef;
  background: #fff;
  color: #475569;
}

.studio__primary-btn {
  border: none;
  background: #2563eb;
  color: #fff;
  min-width: 180px;
}

.studio__form {
  display: flex;
  flex-direction: column;
  gap: 16px;
  margin-bottom: 24px;
}

.studio__field {
  display: flex;
  flex-direction: column;
  gap: 6px;
}

.studio__field > span {
  font-size: 12px;
  font-weight: 600;
  color: #64748b;
}

.studio__input,
.studio__textarea {
  width: 100%;
  padding: 10px 12px;
  border: 1px solid #dbe4ef;
  border-radius: 10px;
  background: #fff;
  font-size: 14px;
  color: #1f2937;
  outline: none;
}

.studio__input:focus,
.studio__textarea:focus {
  border-color: #93c5fd;
  box-shadow: 0 0 0 3px rgba(37, 99, 235, 0.12);
}

.studio__steps {
  list-style: none;
  margin: 0;
  padding: 0;
  display: flex;
  flex-direction: column;
  gap: 16px;
}

.studio__step {
  display: grid;
  grid-template-columns: 220px 1fr;
  gap: 16px;
  padding: 16px;
  border: 1px solid #e2e8f0;
  border-radius: 14px;
  background: #fff;
}

.studio__step-thumb {
  position: relative;
  border-radius: 10px;
  overflow: hidden;
  background: #0f172a;
}

.studio__step-thumb img,
.studio__step-thumb :deep(.step-video) {
  display: block;
  width: 100%;
}

.studio__step-thumb img {
  aspect-ratio: 16 / 9;
  object-fit: cover;
}

.studio__step-time {
  position: absolute;
  left: 8px;
  bottom: 8px;
  padding: 2px 8px;
  border-radius: 999px;
  background: rgba(15, 23, 42, 0.72);
  color: #fff;
  font-size: 11px;
}

.studio__step-body {
  display: flex;
  flex-direction: column;
  gap: 12px;
}

.studio__error {
  margin-top: 16px;
  padding: 12px 14px;
  border-radius: 10px;
  background: #fef2f2;
  color: #b91c1c;
  font-size: 13px;
}

@media (max-width: 900px) {
  .studio {
    flex-direction: column;
  }

  .studio__sidebar {
    width: 100%;
  }

  .studio__sidebar.collapsed {
    width: 100%;
  }

  .studio__step {
    grid-template-columns: 1fr;
  }

  .studio__preview-head {
    flex-direction: column;
  }
}
</style>
