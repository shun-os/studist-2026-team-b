<script setup lang="ts">
import { ref, onMounted, computed } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { getManual, updateManual, type Manual, type Tag } from '@/api/manuals'

const route = useRoute()
const router = useRouter()

const manual = ref<Manual>({
  id: 0,
  title: '',
  description: '',
  tags: [] as Tag[],
  steps: [],
})

const thumbnailFile = ref<File | null>(null)
const thumbnailPreview = ref<string>('')
const stepImages = ref<Record<number, { file: File | null; preview: string }>>({})
const loading = ref(false)
const saving = ref(false)
const tagInput = ref('')
const availableTags = ref(['研修', '新人教育', 'オンボーディング', '人事', '総務', '開発'])
const isComposing = ref(false)
const activePanel = ref<'cover' | number>('cover')
const thumbnailInputRef = ref<HTMLInputElement | null>(null)
const stepImageInputRef = ref<HTMLInputElement | null>(null)
const pendingStepIndex = ref<number | null>(null)

onMounted(async () => {
  const manualId = route.params.id as string
  loading.value = true
  try {
    manual.value = await getManual(manualId)
    if (manual.value.thumbnail_url) {
      thumbnailPreview.value = manual.value.thumbnail_url
    }
    manual.value.steps.forEach((step, index) => {
      if (step.image_url) {
        stepImages.value[index] = { file: null, preview: step.image_url }
      }
    })
  } catch (error) {
    console.error('Failed to load manual:', error)
  } finally {
    loading.value = false
  }
})

const folderName = computed(() => manual.value.tags[0]?.name ?? '未分類')

const visibleStepEntries = computed(() =>
  manual.value.steps
    .map((step, index) => ({ step, index }))
    .filter(({ step }) => !step._destroy),
)

const activeStep = computed(() => {
  if (activePanel.value === 'cover') return null
  return manual.value.steps[activePanel.value as number] ?? null
})

const activeStepIndex = computed(() =>
  activePanel.value === 'cover' ? null : (activePanel.value as number),
)

const formatDateTime = (dateStr?: string): string => {
  if (!dateStr) return ''
  const date = new Date(dateStr)
  const y = date.getFullYear()
  const m = String(date.getMonth() + 1).padStart(2, '0')
  const d = String(date.getDate()).padStart(2, '0')
  const h = String(date.getHours()).padStart(2, '0')
  const min = String(date.getMinutes()).padStart(2, '0')
  return `${y}/${m}/${d} ${h}:${min}`
}

const addStep = () => {
  const maxPosition =
    manual.value.steps.length > 0
      ? Math.max(...manual.value.steps.map((s) => s.position || 0))
      : 0
  const newIndex = manual.value.steps.length
  manual.value.steps.push({
    title: '',
    description: '',
    position: maxPosition + 1,
  })
  activePanel.value = newIndex
}

const removeStep = (index: number) => {
  const step = manual.value.steps[index]
  if (!step) return
  if (step.id) {
    step._destroy = true
  } else {
    manual.value.steps.splice(index, 1)
  }
  if (activePanel.value === index) {
    activePanel.value = 'cover'
  }
}

const removeActiveStep = () => {
  if (activeStepIndex.value !== null) {
    removeStep(activeStepIndex.value)
  }
}

const addTag = () => {
  if (tagInput.value && !manual.value.tags.find((t) => t.name === tagInput.value)) {
    manual.value.tags.push({ id: Date.now(), name: tagInput.value })
    if (!availableTags.value.includes(tagInput.value)) {
      availableTags.value.push(tagInput.value)
    }
    tagInput.value = ''
  }
}

const handleTagEnter = (event: KeyboardEvent) => {
  if (isComposing.value || event.isComposing) return
  addTag()
}

const removeTag = (tag: Tag) => {
  const index = manual.value.tags.findIndex((t) => t.id === tag.id)
  if (index > -1) manual.value.tags.splice(index, 1)
}

const save = async () => {
  saving.value = true
  try {
    const manualId = route.params.id as string
    manual.value.steps.forEach((step, index) => {
      if (!step._destroy) step.position = index + 1
    })
    await updateManual(manualId, manual.value, thumbnailFile.value, stepImages.value)
    router.push(`/manuals/${manualId}`)
  } catch (error) {
    console.error('Failed to save manual:', error)
  } finally {
    saving.value = false
  }
}

const goBack = () => router.push(`/manuals/${route.params.id}`)

const preview = () => router.push(`/manuals/${route.params.id}`)

const handleThumbnailChange = (event: Event) => {
  const file = (event.target as HTMLInputElement).files?.[0]
  if (!file) return
  if (file.size > 5 * 1024 * 1024) {
    alert('ファイルサイズは5MB以下にしてください')
    return
  }
  if (!file.type.startsWith('image/')) {
    alert('画像ファイルを選択してください')
    return
  }
  thumbnailFile.value = file
  const reader = new FileReader()
  reader.onload = (e) => {
    thumbnailPreview.value = e.target?.result as string
  }
  reader.readAsDataURL(file)
}

const openThumbnailPicker = () => thumbnailInputRef.value?.click()

const handleStepImageChange = (event: Event) => {
  const file = (event.target as HTMLInputElement).files?.[0]
  const stepIndex = pendingStepIndex.value
  if (!file || stepIndex === null) return
  if (file.size > 5 * 1024 * 1024) {
    alert('ファイルサイズは5MB以下にしてください')
    return
  }
  if (!file.type.startsWith('image/')) {
    alert('画像ファイルを選択してください')
    return
  }
  const reader = new FileReader()
  reader.onload = (e) => {
    if (!stepImages.value[stepIndex]) {
      stepImages.value[stepIndex] = { file: null, preview: '' }
    }
    stepImages.value[stepIndex].file = file
    stepImages.value[stepIndex].preview = e.target?.result as string
  }
  reader.readAsDataURL(file)
  pendingStepIndex.value = null
}

const openStepImagePicker = (index: number) => {
  pendingStepIndex.value = index
  stepImageInputRef.value?.click()
}

const stepThumb = (index: number): string | undefined => {
  return stepImages.value[index]?.preview || manual.value.steps[index]?.image_url
}
</script>

<template>
  <div class="manual-editor">
    <div v-if="loading" class="manual-editor__loading">
      <v-progress-circular indeterminate color="primary" size="32" />
    </div>

    <template v-else>
      <!-- トップバー -->
      <header class="manual-editor__topbar">
        <div class="manual-editor__topbar-left">
          <button type="button" class="manual-editor__icon-btn" aria-label="戻る" @click="goBack">
            <v-icon icon="mdi-arrow-left" size="20" />
          </button>
          <span class="manual-editor__folder">{{ folderName }}</span>
        </div>
        <div class="manual-editor__topbar-right">
          <button type="button" class="manual-editor__text-btn">
            <v-icon icon="mdi-history" size="16" />
            編集履歴
          </button>
          <button type="button" class="manual-editor__ai-btn" aria-label="AI">
            <v-icon icon="mdi-creation" size="18" />
          </button>
          <button type="button" class="manual-editor__icon-btn" aria-label="メニュー">
            <v-icon icon="mdi-dots-vertical" size="18" />
          </button>
          <button type="button" class="manual-editor__icon-btn" aria-label="ヘルプ">
            <v-icon icon="mdi-help-circle-outline" size="20" />
          </button>
        </div>
      </header>

      <div class="manual-editor__body">
        <!-- 左: ステップ一覧 -->
        <aside class="manual-editor__steps-nav">
          <button
            type="button"
            class="manual-editor__step-item"
            :class="{ active: activePanel === 'cover' }"
            @click="activePanel = 'cover'"
          >
            <div class="manual-editor__step-thumb">
              <img v-if="thumbnailPreview" :src="thumbnailPreview" alt="" />
              <v-icon v-else icon="mdi-image-outline" size="20" color="#94a3b8" />
            </div>
            <div class="manual-editor__step-meta">
              <span class="manual-editor__step-label">表紙</span>
              <span class="manual-editor__step-title">{{ manual.title || 'タイトル未設定' }}</span>
            </div>
          </button>

          <button
            v-for="({ step, index }, i) in visibleStepEntries"
            :key="step.id ?? `new-${index}`"
            type="button"
            class="manual-editor__step-item"
            :class="{ active: activePanel === index }"
            @click="activePanel = index"
          >
            <div class="manual-editor__step-thumb">
              <img v-if="stepThumb(index)" :src="stepThumb(index)" alt="" />
              <v-icon v-else icon="mdi-image-outline" size="20" color="#94a3b8" />
            </div>
            <div class="manual-editor__step-meta">
              <span class="manual-editor__step-label">STEP {{ i + 1 }}</span>
              <span class="manual-editor__step-title">{{ step.title || 'タイトル未設定' }}</span>
            </div>
          </button>
        </aside>

        <!-- 中央: 編集エリア -->
        <main class="manual-editor__main">
          <!-- 表紙 -->
          <div v-if="activePanel === 'cover'" class="manual-editor__panel">
            <div class="manual-editor__panel-header">
              <span class="manual-editor__panel-badge">表紙</span>
            </div>

            <div class="manual-editor__field">
              <input
                v-model="manual.title"
                type="text"
                class="manual-editor__title-input"
                placeholder="タイトルを入力"
                maxlength="50"
              />
              <span class="manual-editor__counter">{{ manual.title.length }}/50</span>
            </div>

            <div class="manual-editor__tags-row">
              <span class="manual-editor__tags-label">検索タグ</span>
              <div class="manual-editor__tags">
                <span v-for="tag in manual.tags" :key="tag.id" class="manual-editor__tag">
                  {{ tag.name }}
                  <button type="button" @click="removeTag(tag)">×</button>
                </span>
              </div>
              <input
                v-model="tagInput"
                type="text"
                class="manual-editor__tag-input"
                placeholder="タグを追加"
                list="tag-suggestions"
                @compositionstart="isComposing = true"
                @compositionend="isComposing = false"
                @keyup.enter="handleTagEnter"
              />
              <datalist id="tag-suggestions">
                <option v-for="t in availableTags" :key="t" :value="t" />
              </datalist>
            </div>

            <div class="manual-editor__media-row">
              <div class="manual-editor__image-box">
                <button type="button" class="manual-editor__image-edit-btn" @click="openThumbnailPicker">
                  画像を編集
                </button>
                <div class="manual-editor__image-area" @click="openThumbnailPicker">
                  <img v-if="thumbnailPreview" :src="thumbnailPreview" alt="" />
                  <v-icon v-else icon="mdi-image-plus" size="40" color="#cbd5e1" />
                </div>
                <input
                  ref="thumbnailInputRef"
                  type="file"
                  accept="image/*"
                  class="manual-editor__file-input"
                  @change="handleThumbnailChange"
                />
              </div>
              <div class="manual-editor__desc-box">
                <textarea
                  v-model="manual.description"
                  class="manual-editor__desc-input"
                  placeholder="説明を入力"
                  maxlength="200"
                />
                <span class="manual-editor__counter manual-editor__counter--desc">
                  {{ manual.description.length }}/200
                </span>
              </div>
            </div>

            <div class="manual-editor__links">
              <button type="button" class="manual-editor__link">外部リンクを追加</button>
              <button type="button" class="manual-editor__link">関連マニュアルを追加</button>
              <button type="button" class="manual-editor__link">位置情報を追加</button>
              <button type="button" class="manual-editor__link">Teachme Player 設定</button>
            </div>
          </div>

          <!-- ステップ -->
          <div v-else-if="activeStep && activeStepIndex !== null" class="manual-editor__panel">
            <div class="manual-editor__panel-header">
              <span class="manual-editor__panel-badge">
                STEP
                {{
                  visibleStepEntries.findIndex((e) => e.index === activeStepIndex) + 1
                }}
              </span>
              <div class="manual-editor__panel-actions">
                <button type="button" class="manual-editor__assist-btn">
                  <v-icon icon="mdi-creation" size="16" />
                  AI文章アシスト
                </button>
                <button type="button" class="manual-editor__delete-btn" @click="removeActiveStep">
                  <v-icon icon="mdi-delete-outline" size="16" />
                  削除
                </button>
              </div>
            </div>

            <div class="manual-editor__field">
              <input
                v-model="activeStep.title"
                type="text"
                class="manual-editor__title-input"
                placeholder="ステップタイトル"
                maxlength="50"
              />
              <span class="manual-editor__counter">{{ activeStep.title.length }}/50</span>
            </div>

            <div class="manual-editor__media-row">
              <div class="manual-editor__image-box">
                <button
                  type="button"
                  class="manual-editor__image-edit-btn"
                  @click="openStepImagePicker(activeStepIndex)"
                >
                  画像を編集
                </button>
                <div class="manual-editor__image-area" @click="openStepImagePicker(activeStepIndex)">
                  <img v-if="stepThumb(activeStepIndex)" :src="stepThumb(activeStepIndex)" alt="" />
                  <v-icon v-else icon="mdi-image-plus" size="40" color="#cbd5e1" />
                </div>
              </div>
              <div class="manual-editor__desc-box">
                <textarea
                  v-model="activeStep.description"
                  class="manual-editor__desc-input"
                  placeholder="説明を入力"
                  maxlength="200"
                />
                <span class="manual-editor__counter manual-editor__counter--desc">
                  {{ activeStep.description.length }}/200
                </span>
              </div>
            </div>

            <div class="manual-editor__links">
              <button type="button" class="manual-editor__link">外部リンクを追加</button>
              <button type="button" class="manual-editor__link">関連マニュアルを追加</button>
              <button type="button" class="manual-editor__link">位置情報を追加</button>
              <button type="button" class="manual-editor__link">Teachme Player 設定</button>
            </div>
          </div>

          <button type="button" class="manual-editor__add-step" @click="addStep">
            <v-icon icon="mdi-plus" size="18" />
            ステップを追加
          </button>

          <input
            ref="stepImageInputRef"
            type="file"
            accept="image/*"
            class="manual-editor__file-input"
            @change="handleStepImageChange"
          />
        </main>

        <!-- 右: クリップボード -->
        <aside class="manual-editor__clipboard">
          <h2 class="manual-editor__clipboard-title">クリップボード</h2>
          <div class="manual-editor__clipboard-empty">
            <v-icon icon="mdi-clipboard-outline" size="40" color="#cbd5e1" />
            <p>クリップボードが登録されていません</p>
            <p class="manual-editor__clipboard-hint">
              ステップをドラッグ＆ドロップすると、簡単に登録できます。
            </p>
          </div>
        </aside>
      </div>

      <!-- フッター -->
      <footer class="manual-editor__footer">
        <div class="manual-editor__footer-left">
          <span class="manual-editor__status">公開中</span>
          <span class="manual-editor__edited">
            最終編集：グループ管理者（{{ formatDateTime(manual.updated_at) }}）
          </span>
        </div>
        <div class="manual-editor__footer-right">
          <button type="button" class="manual-editor__footer-btn" @click="preview">
            <v-icon icon="mdi-eye-outline" size="16" />
            プレビュー
          </button>
          <button type="button" class="manual-editor__footer-btn">下書き保存</button>
          <button type="button" class="manual-editor__update-btn" :disabled="saving" @click="save">
            {{ saving ? '更新中...' : '更新' }}
            <v-icon icon="mdi-chevron-down" size="16" />
          </button>
        </div>
      </footer>
    </template>
  </div>
</template>

<style scoped>
.manual-editor {
  display: flex;
  flex-direction: column;
  height: 100vh;
  background: #e8eaed;
  color: var(--tmb-text);
}

.manual-editor__loading {
  display: flex;
  align-items: center;
  justify-content: center;
  flex: 1;
}

/* Top bar */
.manual-editor__topbar {
  display: flex;
  align-items: center;
  justify-content: space-between;
  height: 48px;
  padding: 0 16px;
  background: var(--tmb-surface);
  border-bottom: 1px solid var(--tmb-border);
  flex-shrink: 0;
}

.manual-editor__topbar-left,
.manual-editor__topbar-right {
  display: flex;
  align-items: center;
  gap: 8px;
}

.manual-editor__folder {
  font-size: 14px;
  font-weight: 500;
  color: var(--tmb-text);
}

.manual-editor__icon-btn {
  width: 36px;
  height: 36px;
  border: none;
  border-radius: var(--tmb-radius-sm);
  background: transparent;
  color: var(--tmb-text-secondary);
  cursor: pointer;
  display: inline-flex;
  align-items: center;
  justify-content: center;
}

.manual-editor__icon-btn:hover {
  background: var(--tmb-border-light);
}

.manual-editor__text-btn {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  height: 32px;
  padding: 0 10px;
  border: none;
  border-radius: var(--tmb-radius-sm);
  background: transparent;
  font-size: 13px;
  color: var(--tmb-text-secondary);
  cursor: pointer;
}

.manual-editor__text-btn:hover {
  background: var(--tmb-border-light);
}

.manual-editor__ai-btn {
  width: 36px;
  height: 36px;
  border: none;
  border-radius: var(--tmb-radius-sm);
  background: linear-gradient(135deg, #6366f1, #3b82f6);
  color: #fff;
  cursor: pointer;
  display: inline-flex;
  align-items: center;
  justify-content: center;
}

/* Body */
.manual-editor__body {
  display: flex;
  flex: 1;
  min-height: 0;
  overflow: hidden;
}

/* Left step nav */
.manual-editor__steps-nav {
  width: 200px;
  flex-shrink: 0;
  background: #3d4a5c;
  overflow-y: auto;
  padding: 8px 0;
}

.manual-editor__step-item {
  display: flex;
  gap: 10px;
  width: 100%;
  padding: 10px 12px;
  border: none;
  background: transparent;
  cursor: pointer;
  text-align: left;
  transition: background var(--tmb-duration) var(--tmb-ease);
}

.manual-editor__step-item:hover {
  background: rgba(255, 255, 255, 0.06);
}

.manual-editor__step-item.active {
  background: rgba(255, 255, 255, 0.12);
}

.manual-editor__step-thumb {
  width: 56px;
  height: 42px;
  flex-shrink: 0;
  border-radius: 3px;
  overflow: hidden;
  background: #2a3441;
  display: flex;
  align-items: center;
  justify-content: center;
}

.manual-editor__step-thumb img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}

.manual-editor__step-meta {
  min-width: 0;
  flex: 1;
}

.manual-editor__step-label {
  display: block;
  font-size: 10px;
  font-weight: 600;
  color: rgba(255, 255, 255, 0.55);
  margin-bottom: 2px;
}

.manual-editor__step-title {
  display: block;
  font-size: 11px;
  line-height: 1.4;
  color: rgba(255, 255, 255, 0.9);
  overflow: hidden;
  text-overflow: ellipsis;
  display: -webkit-box;
  -webkit-line-clamp: 2;
  -webkit-box-orient: vertical;
}

/* Main editor */
.manual-editor__main {
  flex: 1;
  overflow-y: auto;
  padding: 20px 24px 32px;
  min-width: 0;
}

.manual-editor__panel {
  background: var(--tmb-surface);
  border: 1px solid var(--tmb-border);
  border-radius: var(--tmb-radius-sm);
  padding: 0 0 20px;
  margin-bottom: 16px;
}

.manual-editor__panel-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 0 16px;
  margin-bottom: 16px;
}

.manual-editor__panel-badge {
  display: inline-flex;
  align-items: center;
  height: 28px;
  padding: 0 14px;
  background: #4a5568;
  color: #fff;
  font-size: 12px;
  font-weight: 600;
  border-radius: 0 0 4px 4px;
}

.manual-editor__panel-actions {
  display: flex;
  gap: 8px;
  padding-top: 8px;
}

.manual-editor__assist-btn,
.manual-editor__delete-btn {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  height: 32px;
  padding: 0 12px;
  border: 1px solid var(--tmb-border);
  border-radius: var(--tmb-radius-sm);
  background: var(--tmb-surface);
  font-size: 12px;
  color: var(--tmb-text-secondary);
  cursor: pointer;
}

.manual-editor__assist-btn:hover,
.manual-editor__delete-btn:hover {
  background: var(--tmb-table-header-bg);
}

.manual-editor__field {
  position: relative;
  padding: 0 20px;
  margin-bottom: 12px;
}

.manual-editor__title-input {
  width: 100%;
  padding: 8px 60px 8px 0;
  border: none;
  border-bottom: 1px solid var(--tmb-border);
  font-size: 16px;
  font-weight: 500;
  font-family: inherit;
  color: var(--tmb-text);
  outline: none;
}

.manual-editor__title-input:focus {
  border-bottom-color: var(--tmb-blue);
}

.manual-editor__counter {
  position: absolute;
  right: 20px;
  top: 50%;
  transform: translateY(-50%);
  font-size: 12px;
  color: var(--tmb-text-muted);
}

.manual-editor__tags-row {
  display: flex;
  align-items: center;
  flex-wrap: wrap;
  gap: 8px;
  padding: 0 20px;
  margin-bottom: 16px;
  font-size: 13px;
}

.manual-editor__tags-label {
  color: var(--tmb-text-secondary);
  font-weight: 500;
}

.manual-editor__tag {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  padding: 2px 8px;
  background: var(--tmb-border-light);
  border-radius: var(--tmb-radius-pill);
  font-size: 12px;
}

.manual-editor__tag button {
  border: none;
  background: transparent;
  cursor: pointer;
  color: var(--tmb-text-muted);
  padding: 0;
  line-height: 1;
}

.manual-editor__tag-input {
  border: none;
  border-bottom: 1px solid var(--tmb-border);
  font-size: 13px;
  padding: 4px 0;
  outline: none;
  min-width: 120px;
}

.manual-editor__media-row {
  display: flex;
  gap: 20px;
  padding: 0 20px;
  margin-bottom: 16px;
}

.manual-editor__image-box {
  width: 280px;
  flex-shrink: 0;
}

.manual-editor__image-edit-btn {
  display: block;
  width: 100%;
  padding: 6px;
  margin-bottom: 4px;
  border: 1px solid var(--tmb-border);
  border-radius: var(--tmb-radius-sm);
  background: var(--tmb-table-header-bg);
  font-size: 12px;
  color: var(--tmb-text-secondary);
  cursor: pointer;
}

.manual-editor__image-area {
  height: 200px;
  border: 1px solid var(--tmb-border);
  border-radius: var(--tmb-radius-sm);
  overflow: hidden;
  background: #f8fafc;
  display: flex;
  align-items: center;
  justify-content: center;
  cursor: pointer;
}

.manual-editor__image-area img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}

.manual-editor__desc-box {
  flex: 1;
  position: relative;
  min-width: 0;
}

.manual-editor__desc-input {
  width: 100%;
  height: 200px;
  padding: 12px;
  border: 1px solid var(--tmb-border);
  border-radius: var(--tmb-radius-sm);
  font-size: 14px;
  font-family: inherit;
  line-height: 1.7;
  color: var(--tmb-text);
  resize: none;
  outline: none;
}

.manual-editor__desc-input:focus {
  border-color: var(--tmb-blue);
}

.manual-editor__counter--desc {
  position: absolute;
  right: 8px;
  bottom: 8px;
  top: auto;
  transform: none;
}

.manual-editor__links {
  display: flex;
  flex-wrap: wrap;
  gap: 16px;
  padding: 0 20px;
}

.manual-editor__link {
  border: none;
  background: transparent;
  font-size: 13px;
  color: var(--tmb-blue-link);
  cursor: pointer;
  padding: 0;
}

.manual-editor__link:hover {
  text-decoration: underline;
}

.manual-editor__add-step {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  height: 40px;
  padding: 0 20px;
  border: none;
  border-radius: var(--tmb-radius-sm);
  background: var(--tmb-green);
  color: #fff;
  font-size: 14px;
  font-weight: 500;
  cursor: pointer;
}

.manual-editor__add-step:hover {
  background: var(--tmb-green-hover);
}

.manual-editor__file-input {
  display: none;
}

/* Clipboard */
.manual-editor__clipboard {
  width: 220px;
  flex-shrink: 0;
  background: var(--tmb-surface);
  border-left: 1px solid var(--tmb-border);
  padding: 16px;
  overflow-y: auto;
}

.manual-editor__clipboard-title {
  margin: 0 0 16px;
  font-size: 14px;
  font-weight: 600;
}

.manual-editor__clipboard-empty {
  text-align: center;
  padding: 24px 8px;
  color: var(--tmb-text-muted);
  font-size: 12px;
  line-height: 1.6;
}

.manual-editor__clipboard-empty p {
  margin: 8px 0 0;
}

.manual-editor__clipboard-hint {
  font-size: 11px;
  color: var(--tmb-text-muted);
}

/* Footer */
.manual-editor__footer {
  display: flex;
  align-items: center;
  justify-content: space-between;
  height: 52px;
  padding: 0 20px;
  background: var(--tmb-surface);
  border-top: 1px solid var(--tmb-border);
  flex-shrink: 0;
}

.manual-editor__footer-left {
  display: flex;
  align-items: center;
  gap: 12px;
  font-size: 13px;
}

.manual-editor__status {
  font-weight: 600;
  color: var(--tmb-green);
}

.manual-editor__edited {
  color: var(--tmb-text-muted);
}

.manual-editor__footer-right {
  display: flex;
  align-items: center;
  gap: 10px;
}

.manual-editor__footer-btn {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  height: 36px;
  padding: 0 14px;
  border: 1px solid var(--tmb-border);
  border-radius: var(--tmb-radius-sm);
  background: var(--tmb-surface);
  font-size: 13px;
  color: var(--tmb-text);
  cursor: pointer;
}

.manual-editor__footer-btn:hover {
  background: var(--tmb-table-header-bg);
}

.manual-editor__update-btn {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  height: 36px;
  padding: 0 16px;
  border: none;
  border-radius: var(--tmb-radius-sm);
  background: var(--tmb-blue);
  color: #fff;
  font-size: 13px;
  font-weight: 500;
  cursor: pointer;
}

.manual-editor__update-btn:hover:not(:disabled) {
  background: var(--tmb-blue-hover);
}

.manual-editor__update-btn:disabled {
  opacity: 0.6;
  cursor: default;
}
</style>
