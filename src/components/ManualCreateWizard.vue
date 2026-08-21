<script setup lang="ts">
import { computed, ref, watch, onUnmounted } from 'vue'
import { useRouter } from 'vue-router'
import AiAtomIcon from '@/components/AiAtomIcon.vue'
import StudioStepVideo from '@/components/StudioStepVideo.vue'
import VideoCutAdjuster, { type Clip } from '@/components/VideoCutAdjuster.vue'
import {
  analyzeVideo,
  annotateImages,
  saveStudioManual,
  type GeneratedStep,
  type StudioAnalysisResult,
} from '@/api/studio'
import { createManual } from '@/api/manuals'
import { storeAiVideoSession } from '@/utils/aiVideoSession'

export type WizardStep = 'folder' | 'ai-menu' | 'video' | 'trim' | 'proposal' | 'manual'

const props = defineProps<{
  initialStep?: WizardStep
}>()

const emit = defineEmits<{
  close: []
}>()

const router = useRouter()

const step = ref<WizardStep>(props.initialStep ?? 'folder')
const folder = ref('初期フォルダ')
const splitMethod = ref('action')
const audioLanguage = ref('ja')
const videoFile = ref<File | null>(null)
const videoDescription = ref('')
const videoMenuOpen = ref(false)
const analyzing = ref(false)
const aiGenerating = ref(false)
const uploadProgress = ref(0)
const errorMessage = ref('')
const saving = ref(false)
const annotatingImages = ref(false)
const proposalActionsReady = ref(false)

const analysis = ref<StudioAnalysisResult | null>(null)
const originalClips = ref<Clip[]>([])
const clips = ref<Clip[]>([])
const editableTitle = ref('')
const editableDescription = ref('')
const videoObjectUrl = ref<string | null>(null)

const videoInputRef = ref<HTMLInputElement | null>(null)

const folders = ['初期フォルダ', '研修', 'オンボーディング', '総務']

const canRunVideo = computed(
  () => !!videoFile.value && videoDescription.value.trim().length > 0 && !analyzing.value,
)

const progressLabel = computed(() =>
  uploadProgress.value < 35 ? '準備しています' : '動画を解析しています',
)

const modalTitle = computed(() => {
  if (step.value === 'folder' || step.value === 'manual') return '新規マニュアル作成'
  if (step.value === 'trim') return '切り出し位置の調整'
  return 'AIで作成'
})

const showBack = computed(
  () => step.value !== 'folder' && step.value !== 'trim',
)

const isFullscreenStep = computed(() => step.value === 'trim' || step.value === 'proposal')

const toClips = (steps: GeneratedStep[]): Clip[] =>
  steps.map((item, index) => ({
    id: `${item.position}-${index}-${item.start_time}`,
    title: item.title,
    description: item.description,
    start_time: item.start_time,
    end_time: item.end_time,
    thumbnail_base64: item.thumbnail_base64,
  }))

const clipsToSteps = (): GeneratedStep[] =>
  clips.value.map((clip, index) => ({
    title: clip.title || clip.description.slice(0, 24) || `ステップ ${index + 1}`,
    description: clip.description,
    position: index + 1,
    start_time: clip.start_time,
    end_time: clip.end_time,
    thumbnail_base64: clip.thumbnail_base64,
  }))

const revokeVideoUrl = () => {
  if (videoObjectUrl.value) {
    URL.revokeObjectURL(videoObjectUrl.value)
    videoObjectUrl.value = null
  }
}

watch(videoFile, (file) => {
  revokeVideoUrl()
  if (file) videoObjectUrl.value = URL.createObjectURL(file)
})

onUnmounted(revokeVideoUrl)

const close = () => {
  emit('close')
  router.push('/manuals')
}

const goBack = () => {
  errorMessage.value = ''
  if (step.value === 'ai-menu') step.value = 'folder'
  else if (step.value === 'video') step.value = 'ai-menu'
  else if (step.value === 'proposal') {
    proposalActionsReady.value = false
    annotatingImages.value = false
    step.value = 'trim'
  }
  else if (step.value === 'manual') step.value = 'folder'
}

const openAiMenu = () => {
  step.value = 'ai-menu'
}

const openVideoForm = () => {
  step.value = 'video'
}

const onVideoFileChange = (event: Event) => {
  const file = (event.target as HTMLInputElement).files?.[0]
  if (!file) return
  if (!file.type.startsWith('video/')) {
    errorMessage.value = '動画ファイルを選択してください'
    return
  }
  errorMessage.value = ''
  videoFile.value = file
  videoMenuOpen.value = false
}

const runVideoAnalysis = async () => {
  if (!videoFile.value || !canRunVideo.value) return

  analyzing.value = true
  uploadProgress.value = 8
  errorMessage.value = ''

  const progressTimer = window.setInterval(() => {
    uploadProgress.value = Math.min(uploadProgress.value + 6, 92)
  }, 700)

  try {
    const result = await analyzeVideo(videoFile.value, videoDescription.value, {
      splitMethod: splitMethod.value,
      language: audioLanguage.value,
    })
    uploadProgress.value = 100
    analysis.value = result
    editableTitle.value = result.title
    editableDescription.value = result.description
    const nextClips = toClips(result.steps)
    originalClips.value = nextClips.map((clip) => ({ ...clip }))
    clips.value = nextClips.map((clip) => ({ ...clip }))
    step.value = 'trim'
    aiGenerating.value = true
    window.setTimeout(() => {
      aiGenerating.value = false
    }, 1400)
  } catch (error) {
    errorMessage.value = error instanceof Error ? error.message : '動画の解析に失敗しました'
  } finally {
    window.clearInterval(progressTimer)
    analyzing.value = false
    uploadProgress.value = 0
  }
}

const resetClips = () => {
  clips.value = originalClips.value.map((clip) => ({ ...clip }))
}

const confirmCuts = (nextClips: Clip[]) => {
  clips.value = nextClips
  annotatingImages.value = false
  proposalActionsReady.value = false
  // 確定クリックが直後の「一括AI強調」へ貫通しないよう、画面切替を次フレームまで遅らせる
  window.setTimeout(() => {
    step.value = 'proposal'
    window.setTimeout(() => {
      proposalActionsReady.value = true
    }, 250)
  }, 0)
}

const startBulkAiAnnotate = () => {
  if (!proposalActionsReady.value || annotatingImages.value || saving.value) return
  void annotateClipImages()
}

const annotateClipImages = async () => {
  if (!clips.value.length || annotatingImages.value) return
  annotatingImages.value = true
  errorMessage.value = ''
  try {
    const results = await annotateImages(
      clips.value.map((clip, index) => ({
        position: index + 1,
        imageBase64: clip.thumbnail_base64,
        title: clip.title,
        description: clip.description,
        stepNumber: index + 1,
      })),
    )
    results.forEach((item) => {
      const clip = clips.value[item.position - 1]
      if (clip?.thumbnail_base64 && item.image_base64) {
        clip.thumbnail_base64 = item.image_base64
      }
    })
  } catch (error) {
    errorMessage.value =
      error instanceof Error ? error.message : 'ステップ画像のAI強調に失敗しました'
  } finally {
    annotatingImages.value = false
  }
}

const saveVideoManual = async () => {
  if (!clips.value.length) return
  saving.value = true
  errorMessage.value = ''

  try {
    const { id } = await saveStudioManual({
      title: editableTitle.value.trim() || videoDescription.value.trim() || '動画から作成したマニュアル',
      description: editableDescription.value,
      steps: clipsToSteps(),
      folder: folder.value,
    })
    if (videoFile.value) {
      storeAiVideoSession(
        id,
        videoFile.value,
        clipsToSteps(),
        analysis.value?.duration ?? 0,
      )
    }
    router.push(`/manuals/${id}/edit?from=ai`)
  } catch (error) {
    errorMessage.value = error instanceof Error ? error.message : 'マニュアルの保存に失敗しました'
  } finally {
    saving.value = false
  }
}

const createBlankManual = async () => {
  saving.value = true
  try {
    const created = await createManual({
      id: 0,
      title: '無題のマニュアル',
      description: '',
      tags: [{ id: 0, name: folder.value }],
      steps: [{ title: 'ステップ 1', description: '', position: 1 }],
    })
    router.push(`/manuals/${created.id}/edit`)
  } catch (error) {
    errorMessage.value = error instanceof Error ? error.message : 'マニュアルの作成に失敗しました'
  } finally {
    saving.value = false
  }
}

const formatClock = (seconds: number) => {
  const m = Math.floor(seconds / 60)
  const s = Math.floor(seconds % 60)
  return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`
}

const formatRange = (start: number, end: number) =>
  `${formatClock(start)} - ${formatClock(end)}`
</script>

<template>
  <Teleport to="body">
    <div class="wizard-backdrop" :class="{ fullscreen: isFullscreenStep }" @click.self="close">
      <VideoCutAdjuster
        v-if="step === 'trim' && videoObjectUrl && analysis"
        :video-src="videoObjectUrl"
        :duration="analysis.duration"
        :clips="clips"
        :generating="aiGenerating"
        @cancel="step = 'video'"
        @reset="resetClips"
        @confirm.stop="confirmCuts"
      />

      <div
        v-else
        class="wizard-modal"
        :class="{ wide: step === 'proposal' }"
      >
        <header class="wizard-modal__head">
          <div class="wizard-modal__head-side">
            <button v-if="showBack" type="button" class="wizard-modal__icon-btn" @click="goBack">
              <v-icon icon="mdi-chevron-left" size="22" />
            </button>
          </div>
          <h2 class="wizard-modal__title">{{ modalTitle }}</h2>
          <div class="wizard-modal__head-side wizard-modal__head-side--right">
            <button type="button" class="wizard-modal__icon-btn" aria-label="閉じる" @click="close">
              <v-icon icon="mdi-close" size="20" />
            </button>
          </div>
        </header>

        <div v-if="step === 'folder'" class="wizard-modal__body">
          <label class="wizard-field">
            <span>フォルダ</span>
            <select v-model="folder" class="wizard-select">
              <option v-for="item in folders" :key="item" :value="item">{{ item }}</option>
            </select>
          </label>
          <a href="#" class="wizard-link" @click.prevent>Teachme AIとは？</a>
        </div>

        <div v-else-if="step === 'ai-menu'" class="wizard-modal__body wizard-modal__body--ai">
          <div class="wizard-promo">
            <p class="wizard-promo__badge">新機能</p>
            <p class="wizard-promo__title">素材をまとめて、AIが1つのマニュアルに</p>
            <p class="wizard-promo__desc">
              複数の動画やExcelファイルをアップロードし、チャットで指示を出すだけでマニュアルを作成できます。
            </p>
          </div>
          <div class="wizard-ai-grid">
            <button type="button" class="wizard-ai-card" disabled>
              <v-icon icon="mdi-file-document-edit-outline" size="28" />
              <span>文章から作成</span>
            </button>
            <button type="button" class="wizard-ai-card is-active" @click="openVideoForm">
              <v-icon icon="mdi-movie-open-outline" size="28" />
              <span>動画から作成</span>
            </button>
            <button type="button" class="wizard-ai-card" disabled>
              <v-icon icon="mdi-file-pdf-box" size="28" />
              <span>PDFから作成</span>
            </button>
          </div>
        </div>

        <div v-else-if="step === 'video'" class="wizard-modal__body">
          <div class="wizard-video-select">
            <p class="wizard-label">動画ファイルを選択</p>
            <div class="wizard-dropdown" @click.stop>
              <button
                type="button"
                class="wizard-btn wizard-btn--primary"
                @click="videoMenuOpen = !videoMenuOpen"
              >
                動画を選択
                <v-icon icon="mdi-chevron-down" size="18" />
              </button>
              <div v-if="videoMenuOpen" class="wizard-dropdown__menu">
                <button type="button" @click="videoInputRef?.click()">
                  端末内のファイルをアップロード
                </button>
                <button type="button" disabled>画面を録画してアップロード</button>
                <button type="button" disabled>メディアライブラリから選択</button>
              </div>
            </div>
            <p class="wizard-file-name">
              選択されたファイル：{{ videoFile?.name ?? '未選択' }}
            </p>
            <input
              ref="videoInputRef"
              type="file"
              accept="video/*"
              class="wizard-hidden-input"
              @change="onVideoFileChange"
            />
          </div>

          <div class="wizard-field">
            <span class="wizard-label-row">
              分割方法
              <v-icon icon="mdi-help-circle-outline" size="16" class="wizard-help" />
            </span>
            <button type="button" class="wizard-chip is-active">動作で分割</button>
          </div>

          <label class="wizard-field">
            <span>動画内の音声の言語</span>
            <select v-model="audioLanguage" class="wizard-select">
              <option value="ja">日本語</option>
              <option value="en">英語</option>
            </select>
          </label>

          <label class="wizard-field">
            <span>精度を高めるために動画の内容を教えてください <em>*</em></span>
            <textarea
              v-model="videoDescription"
              class="wizard-textarea"
              rows="4"
              placeholder="例）出張申請のやり方"
            />
          </label>

          <p v-if="errorMessage" class="wizard-error">{{ errorMessage }}</p>
        </div>

        <div v-else-if="step === 'proposal'" class="wizard-modal__body wizard-modal__body--proposal">
          <p class="wizard-proposal-kicker">AIからの提案</p>

          <section class="wizard-cover">
            <div class="wizard-cover__media">
              <img v-if="clips[0]" :src="clips[0].thumbnail_base64" alt="" />
              <button type="button" class="wizard-cover__change">表紙画像を変更</button>
            </div>
            <div class="wizard-cover__copy">
              <input v-model="editableTitle" type="text" class="wizard-cover__title" />
              <textarea v-model="editableDescription" rows="4" class="wizard-cover__desc" />
            </div>
          </section>

          <section v-for="(clip, index) in clips" :key="clip.id" class="wizard-proposal-step">
            <span class="wizard-proposal-step__badge">STEP {{ index + 1 }}</span>
            <div class="wizard-proposal-step__media">
              <StudioStepVideo
                v-if="videoObjectUrl"
                :src="videoObjectUrl"
                :start-time="clip.start_time"
                :end-time="clip.end_time"
                :poster="clip.thumbnail_base64"
              />
              <span class="wizard-proposal-step__time">
                {{ formatRange(clip.start_time, clip.end_time) }}
              </span>
            </div>
            <div class="wizard-proposal-step__copy">
              <input v-model="clip.title" type="text" class="wizard-cover__title" />
              <textarea v-model="clip.description" rows="3" class="wizard-cover__desc" />
            </div>
          </section>

          <p v-if="errorMessage" class="wizard-error">{{ errorMessage }}</p>
        </div>

        <div v-else-if="step === 'manual'" class="wizard-modal__body">
          <p class="wizard-manual-desc">空のマニュアルを作成し、編集画面で内容を入力します。</p>
          <label class="wizard-field">
            <span>フォルダ</span>
            <select v-model="folder" class="wizard-select">
              <option v-for="item in folders" :key="item" :value="item">{{ item }}</option>
            </select>
          </label>
        </div>

        <footer v-if="step !== 'trim'" class="wizard-modal__foot">
          <template v-if="step === 'folder'">
            <button type="button" class="wizard-btn wizard-btn--outline-ai" @click="openAiMenu">
              <AiAtomIcon :size="16" />
              AIで作成
            </button>
            <button
              type="button"
              class="wizard-btn wizard-btn--primary"
              :disabled="saving"
              @click="createBlankManual"
            >
              マニュアル作成
            </button>
          </template>

          <template v-else-if="step === 'video'">
            <p class="wizard-foot-note">提案に時間がかかる場合があります</p>
            <button
              type="button"
              class="wizard-btn wizard-btn--primary"
              :disabled="!canRunVideo"
              @click="runVideoAnalysis"
            >
              実行
            </button>
          </template>

          <template v-else-if="step === 'proposal'">
            <button
              type="button"
              class="wizard-btn wizard-btn--outline-ai"
              :disabled="!proposalActionsReady || annotatingImages || saving"
              @click.stop="startBulkAiAnnotate"
            >
              <AiAtomIcon :size="16" />
              {{ annotatingImages ? '画像を強調中...' : '一括AI強調' }}
            </button>
            <button
              type="button"
              class="wizard-btn wizard-btn--primary"
              :disabled="!proposalActionsReady || saving || annotatingImages"
              @click.stop="saveVideoManual"
            >
              マニュアル作成
            </button>
          </template>

          <template v-else-if="step === 'manual'">
            <button type="button" class="wizard-btn wizard-btn--ghost" @click="goBack">戻る</button>
            <button
              type="button"
              class="wizard-btn wizard-btn--primary"
              :disabled="saving"
              @click="createBlankManual"
            >
              作成して編集
            </button>
          </template>
        </footer>

        <div v-if="analyzing || annotatingImages" class="wizard-progress-layer">
          <div class="wizard-progress-card">
            <v-progress-circular v-if="annotatingImages" indeterminate color="primary" size="28" />
            <p>{{ annotatingImages ? 'ステップ画像をAIで強調しています' : progressLabel }}</p>
            <div v-if="analyzing" class="wizard-progress">
              <div class="wizard-progress__bar" :style="{ width: `${uploadProgress}%` }" />
            </div>
            <p v-if="analyzing" class="wizard-progress__label">{{ uploadProgress }}%</p>
          </div>
        </div>
      </div>
    </div>
  </Teleport>
</template>

<style scoped>
.wizard-backdrop {
  position: fixed;
  inset: 0;
  z-index: 2000;
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 24px;
  background: rgba(15, 23, 42, 0.45);
}

.wizard-modal {
  position: relative;
  width: min(560px, 100%);
  max-height: calc(100vh - 48px);
  display: flex;
  flex-direction: column;
  background: #fff;
  border-radius: 12px;
  box-shadow: 0 24px 48px rgba(15, 23, 42, 0.18);
  overflow: hidden;
}

.wizard-modal.wide {
  width: min(760px, 100%);
}

.wizard-modal__head {
  display: grid;
  grid-template-columns: 40px 1fr 40px;
  align-items: center;
  gap: 8px;
  padding: 18px 20px;
  border-bottom: 1px solid var(--tmb-border);
}

.wizard-modal__head-side {
  display: flex;
  align-items: center;
}

.wizard-modal__head-side--right {
  justify-content: flex-end;
}

.wizard-modal__icon-btn {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  width: 32px;
  height: 32px;
  border: none;
  border-radius: 8px;
  background: transparent;
  color: var(--tmb-text-secondary);
  cursor: pointer;
}

.wizard-modal__title {
  margin: 0;
  font-size: 18px;
  font-weight: 700;
  color: var(--tmb-text);
  text-align: center;
}

.wizard-modal__body {
  padding: 20px 24px;
  overflow: auto;
}

.wizard-modal__body--ai {
  padding-top: 12px;
}

.wizard-modal__body--proposal {
  padding-top: 16px;
}

.wizard-modal__foot {
  display: flex;
  align-items: center;
  justify-content: flex-end;
  gap: 12px;
  padding: 16px 24px 20px;
  border-top: 1px solid var(--tmb-border);
}

.wizard-field {
  display: flex;
  flex-direction: column;
  gap: 8px;
  margin-bottom: 16px;
}

.wizard-field > span {
  font-size: 13px;
  font-weight: 600;
  color: var(--tmb-text);
}

.wizard-field em {
  color: #dc2626;
  font-style: normal;
}

.wizard-select,
.wizard-input,
.wizard-textarea {
  width: 100%;
  padding: 10px 12px;
  border: 1px solid var(--tmb-border);
  border-radius: 8px;
  font-size: 14px;
  color: var(--tmb-text);
  background: #fff;
}

.wizard-textarea {
  resize: vertical;
  min-height: 96px;
}

.wizard-chip {
  align-self: flex-start;
  height: 36px;
  padding: 0 14px;
  border: 1px solid #bfdbfe;
  border-radius: 8px;
  background: #eff6ff;
  color: #2563eb;
  font-size: 13px;
  font-weight: 600;
}

.wizard-link {
  font-size: 13px;
  color: var(--tmb-blue-link);
  text-decoration: none;
}

.wizard-btn {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  gap: 8px;
  height: 40px;
  padding: 0 18px;
  border-radius: 8px;
  border: none;
  font-size: 14px;
  font-weight: 600;
  cursor: pointer;
}

.wizard-btn:disabled {
  opacity: 0.45;
  cursor: not-allowed;
}

.wizard-btn--primary {
  background: var(--tmb-blue);
  color: #fff;
}

.wizard-btn--outline-ai {
  border: 1px solid var(--tmb-blue);
  background: #fff;
  color: var(--tmb-blue);
}

.wizard-btn--ghost {
  border: 1px solid var(--tmb-border);
  background: #fff;
  color: var(--tmb-text-secondary);
}

.wizard-promo {
  margin-bottom: 20px;
  padding: 16px;
  border-radius: 10px;
  background: linear-gradient(135deg, #eff6ff, #f5f3ff);
}

.wizard-promo__badge {
  margin: 0 0 6px;
  font-size: 12px;
  font-weight: 700;
  color: var(--tmb-blue);
}

.wizard-promo__title {
  margin: 0 0 6px;
  font-size: 15px;
  font-weight: 700;
}

.wizard-promo__desc {
  margin: 0;
  font-size: 12px;
  color: var(--tmb-text-secondary);
  line-height: 1.5;
}

.wizard-ai-grid {
  display: grid;
  grid-template-columns: repeat(3, 1fr);
  gap: 12px;
}

.wizard-ai-card {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 10px;
  min-height: 120px;
  padding: 16px;
  border: 1px solid var(--tmb-border);
  border-radius: 10px;
  background: #fff;
  color: var(--tmb-text);
  font-size: 13px;
  font-weight: 600;
  cursor: pointer;
}

.wizard-ai-card:disabled {
  opacity: 0.45;
  cursor: not-allowed;
}

.wizard-ai-card.is-active,
.wizard-ai-card:not(:disabled):hover {
  border-color: var(--tmb-blue);
  background: var(--tmb-blue-soft);
  color: var(--tmb-blue);
}

.wizard-label {
  margin: 0 0 8px;
  font-size: 13px;
  font-weight: 600;
}

.wizard-label-row {
  display: inline-flex;
  align-items: center;
  gap: 6px;
}

.wizard-help {
  color: var(--tmb-text-muted);
}

.wizard-video-select {
  margin-bottom: 16px;
}

.wizard-dropdown {
  position: relative;
  display: inline-block;
}

.wizard-dropdown__menu {
  position: absolute;
  top: calc(100% + 6px);
  left: 0;
  z-index: 10;
  min-width: 260px;
  padding: 6px 0;
  background: #fff;
  border: 1px solid var(--tmb-border);
  border-radius: 8px;
  box-shadow: var(--tmb-shadow-lg);
}

.wizard-dropdown__menu button {
  display: block;
  width: 100%;
  padding: 10px 14px;
  border: none;
  background: transparent;
  text-align: left;
  font-size: 13px;
  cursor: pointer;
}

.wizard-dropdown__menu button:hover:not(:disabled) {
  background: var(--tmb-table-header-bg);
}

.wizard-dropdown__menu button:disabled {
  color: var(--tmb-text-muted);
  cursor: not-allowed;
}

.wizard-file-name {
  margin: 10px 0 0;
  font-size: 12px;
  color: var(--tmb-text-secondary);
}

.wizard-hidden-input {
  display: none;
}

.wizard-foot-note {
  margin: 0 auto 0 0;
  font-size: 12px;
  color: var(--tmb-text-muted);
}

.wizard-error {
  margin: 0;
  padding: 10px 12px;
  border-radius: 8px;
  background: #fef2f2;
  color: #b91c1c;
  font-size: 13px;
}

.wizard-manual-desc {
  margin: 0 0 16px;
  font-size: 14px;
  color: var(--tmb-text-secondary);
}

.wizard-progress-layer {
  position: absolute;
  inset: 0;
  z-index: 20;
  display: flex;
  align-items: center;
  justify-content: center;
  background: rgba(255, 255, 255, 0.35);
}

.wizard-progress-card {
  width: 320px;
  padding: 28px 24px 20px;
  border-radius: 12px;
  background: #fff;
  box-shadow: 0 18px 40px rgba(15, 23, 42, 0.16);
  text-align: center;
}

.wizard-progress-card p {
  margin: 0 0 16px;
  font-size: 15px;
  font-weight: 600;
}

.wizard-progress {
  width: 100%;
  height: 8px;
  border-radius: 999px;
  background: #e2e8f0;
  overflow: hidden;
}

.wizard-progress__bar {
  height: 100%;
  background: #3b82f6;
  transition: width 0.3s ease;
}

.wizard-progress__label {
  margin: 10px 0 0 !important;
  text-align: right !important;
  font-size: 13px !important;
  font-weight: 600;
  color: #3b82f6;
}

.wizard-proposal-kicker {
  margin: 0 0 16px;
  font-size: 13px;
  font-weight: 700;
  color: #64748b;
}

.wizard-cover,
.wizard-proposal-step {
  display: grid;
  grid-template-columns: 180px 1fr;
  gap: 16px;
  margin-bottom: 28px;
}

.wizard-cover__media img,
.wizard-proposal-step__media :deep(.step-video) {
  display: block;
  width: 100%;
  aspect-ratio: 3 / 4;
  object-fit: cover;
  border-radius: 8px;
  background: #0f172a;
}

.wizard-proposal-step__media :deep(.step-video),
.wizard-proposal-step__media :deep(.step-video__media) {
  aspect-ratio: 16 / 9;
}

.wizard-cover__change {
  display: block;
  width: 100%;
  margin-top: 8px;
  border: none;
  background: transparent;
  color: #2563eb;
  font-size: 12px;
  cursor: pointer;
}

.wizard-cover__title {
  width: 100%;
  margin-bottom: 10px;
  border: none;
  border-bottom: 1px solid #e2e8f0;
  font-size: 18px;
  font-weight: 700;
  outline: none;
}

.wizard-cover__desc {
  width: 100%;
  border: none;
  resize: vertical;
  font-size: 14px;
  line-height: 1.7;
  color: #475569;
  outline: none;
}

.wizard-proposal-step {
  position: relative;
  padding-top: 8px;
}

.wizard-proposal-step__badge {
  position: absolute;
  top: -8px;
  left: 0;
  display: inline-flex;
  align-items: center;
  height: 22px;
  padding: 0 10px;
  border-radius: 999px;
  background: #4b5563;
  color: #fff;
  font-size: 11px;
  font-weight: 700;
}

.wizard-proposal-step__media {
  position: relative;
}

.wizard-proposal-step__time {
  position: absolute;
  left: 8px;
  bottom: 8px;
  z-index: 2;
  padding: 2px 8px;
  border-radius: 4px;
  background: rgba(15, 23, 42, 0.75);
  color: #fff;
  font-size: 11px;
}

@media (max-width: 768px) {
  .wizard-ai-grid,
  .wizard-cover,
  .wizard-proposal-step {
    grid-template-columns: 1fr;
  }

  .wizard-modal.wide {
    width: 100%;
  }
}
</style>
