<script setup lang="ts">
import { ref, onMounted, onUnmounted, computed } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import {
  deleteManual,
  duplicateManual,
  getManual,
  updateManual,
  type Manual,
  type Tag,
} from '@/api/manuals'
import StudioStepVideo from '@/components/StudioStepVideo.vue'
import StepVideoEditorModal, {
  type StepVideoEditResult,
} from '@/components/StepVideoEditorModal.vue'
import ImageEditorModal from '@/components/ImageEditorModal.vue'
import {
  clearAiVideoSession,
  getAiVideoSession,
  updateAiVideoClip,
  type AiVideoSession,
} from '@/utils/aiVideoSession'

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
const generatingSteps = ref(false)
const activePanel = ref<'cover' | number>('cover')
const thumbnailInputRef = ref<HTMLInputElement | null>(null)
const stepImageInputRef = ref<HTMLInputElement | null>(null)
const pendingStepIndex = ref<number | null>(null)
const coverPanelRef = ref<HTMLElement | null>(null)
const stepPanelRefs = ref<Record<number, HTMLElement | null>>({})
const aiVideoSession = ref<AiVideoSession | null>(null)
const mainRef = ref<HTMLElement | null>(null)
const editingStepIndex = ref<number | null>(null)
const editingImageTarget = ref<'cover' | number | null>(null)
const menuOpen = ref(false)
const menuRef = ref<HTMLElement | null>(null)
const menuProcessing = ref(false)

onMounted(async () => {
  window.addEventListener('click', onDocumentClick)

  const manualId = route.params.id as string
  loading.value = true
  generatingSteps.value = route.query.from === 'ai'
  try {
    manual.value = await getManual(manualId)
    aiVideoSession.value = getAiVideoSession(Number(manualId))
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
    if (generatingSteps.value) {
      window.setTimeout(() => {
        generatingSteps.value = false
      }, 1800)
    }
  }
})

const onDocumentClick = (event: MouseEvent) => {
  if (!menuOpen.value) return
  const el = menuRef.value
  if (el && !el.contains(event.target as Node)) {
    menuOpen.value = false
  }
}

onUnmounted(() => {
  window.removeEventListener('click', onDocumentClick)
  clearAiVideoSession()
})

const toggleMenu = () => {
  menuOpen.value = !menuOpen.value
}

const closeMenu = () => {
  menuOpen.value = false
}

const showComingSoon = (label: string) => {
  closeMenu()
  window.alert(`${label}は準備中です`)
}

const duplicateCurrentManual = async () => {
  closeMenu()
  if (!manual.value.id) return
  menuProcessing.value = true
  try {
    const copy = await duplicateManual(String(manual.value.id))
    router.push(`/manuals/${copy.id}/edit`)
  } catch (error) {
    console.error('Failed to duplicate manual:', error)
    window.alert('マニュアルの複製に失敗しました')
  } finally {
    menuProcessing.value = false
  }
}

const deleteCurrentManual = async () => {
  closeMenu()
  if (!manual.value.id) return
  const confirmed = window.confirm(
    'このマニュアルを削除しますか？この操作は取り消せません。',
  )
  if (!confirmed) return

  menuProcessing.value = true
  try {
    await deleteManual(String(manual.value.id))
    router.push('/manuals')
  } catch (error) {
    console.error('Failed to delete manual:', error)
    window.alert('マニュアルの削除に失敗しました')
  } finally {
    menuProcessing.value = false
  }
}

const folderName = computed(() => manual.value.tags[0]?.name ?? '未分類')

const visibleStepEntries = computed(() =>
  manual.value.steps
    .map((step, index) => ({ step, index }))
    .filter(({ step }) => !step._destroy),
)

const hasVideoMode = computed(() => !!aiVideoSession.value?.videoObjectUrl)

const videoSrc = computed(() => aiVideoSession.value?.videoObjectUrl ?? '')

const setStepPanelRef = (index: number, el: unknown) => {
  stepPanelRefs.value[index] = (el as HTMLElement | null) ?? null
}

const scrollToPanel = (panel: 'cover' | number) => {
  activePanel.value = panel
  const target =
    panel === 'cover' ? coverPanelRef.value : stepPanelRefs.value[panel as number]
  target?.scrollIntoView({ behavior: 'smooth', block: 'start' })
}

const handleMainScroll = () => {
  const main = mainRef.value
  if (!main) return

  const scrollTop = main.scrollTop + 80
  const coverBottom = coverPanelRef.value
    ? coverPanelRef.value.offsetTop + coverPanelRef.value.offsetHeight
    : 0

  if (scrollTop < coverBottom) {
    activePanel.value = 'cover'
    return
  }

  let current: 'cover' | number = 'cover'
  for (const { index } of visibleStepEntries.value) {
    const el = stepPanelRefs.value[index]
    if (el && el.offsetTop <= scrollTop) {
      current = index
    }
  }
  activePanel.value = current
}

const stepClip = (index: number) => {
  const entryIndex = visibleStepEntries.value.findIndex((item) => item.index === index)
  if (entryIndex < 0) return null
  return aiVideoSession.value?.clips[entryIndex] ?? null
}

const stepClipIndex = (index: number): number =>
  visibleStepEntries.value.findIndex((item) => item.index === index)

const editingStep = computed(() => {
  if (editingStepIndex.value === null) return null
  return manual.value.steps[editingStepIndex.value] ?? null
})

const editingClip = computed(() => {
  if (editingStepIndex.value === null) return null
  return stepClip(editingStepIndex.value)
})

const videoDuration = computed(() => {
  const session = aiVideoSession.value
  if (!session) return 0
  if (session.duration > 0) return session.duration
  return session.clips.reduce((max, clip) => Math.max(max, clip.end_time), 0)
})

const openVideoEditor = (index: number) => {
  if (!hasVideoMode.value || !stepClip(index)) return
  editingStepIndex.value = index
}

const closeVideoEditor = () => {
  editingStepIndex.value = null
}

const applyVideoEdit = (result: StepVideoEditResult) => {
  const stepIndex = editingStepIndex.value
  if (stepIndex === null || !manual.value.id) return

  const clipIndex = stepClipIndex(stepIndex)
  if (clipIndex < 0) return

  updateAiVideoClip(manual.value.id, clipIndex, {
    start_time: result.start_time,
    end_time: result.end_time,
    remove_audio: result.remove_audio,
  })

  aiVideoSession.value = getAiVideoSession(manual.value.id)

  const step = manual.value.steps[stepIndex]
  if (step) {
    step.description = result.description
  }

  editingStepIndex.value = null
}

const isStepMuted = (index: number): boolean => stepClip(index)?.remove_audio ?? false

const formatTimeRange = (start: number, end: number): string => {
  const format = (seconds: number) => {
    const m = Math.floor(seconds / 60)
    const s = Math.floor(seconds % 60)
    return `${m}:${String(s).padStart(2, '0')}`
  }
  return `${format(start)} - ${format(end)}`
}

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
  window.setTimeout(() => scrollToPanel(newIndex), 50)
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

const removeStepAt = (index: number) => {
  removeStep(index)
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
    editingImageTarget.value = 'cover'
  }
  reader.readAsDataURL(file)
  ;(event.target as HTMLInputElement).value = ''
}

const openThumbnailFilePicker = () => thumbnailInputRef.value?.click()

const openThumbnailPicker = () => {
  editingImageTarget.value = 'cover'
}

const openStepImagePicker = (index: number) => {
  editingImageTarget.value = index
}

const closeImageEditor = () => {
  editingImageTarget.value = null
}

const editingImageSrc = computed(() => {
  if (editingImageTarget.value === 'cover') return thumbnailPreview.value || undefined
  if (typeof editingImageTarget.value === 'number') {
    return stepThumb(editingImageTarget.value)
  }
  return undefined
})

const editingImageTitle = computed(() => {
  if (editingImageTarget.value === 'cover') return manual.value.title
  if (typeof editingImageTarget.value === 'number') {
    return manual.value.steps[editingImageTarget.value]?.title ?? ''
  }
  return ''
})

const editingImageDescription = computed(() => {
  if (editingImageTarget.value === 'cover') return manual.value.description
  if (typeof editingImageTarget.value === 'number') {
    return manual.value.steps[editingImageTarget.value]?.description ?? ''
  }
  return ''
})

const editingImageStepNumber = computed(() => {
  if (typeof editingImageTarget.value !== 'number') return undefined
  const index = visibleStepEntries.value.findIndex((item) => item.index === editingImageTarget.value)
  return index >= 0 ? index + 1 : undefined
})

const applyImageEdit = (dataUrl: string, file: File) => {
  if (editingImageTarget.value === 'cover') {
    thumbnailPreview.value = dataUrl
    thumbnailFile.value = file
  } else if (typeof editingImageTarget.value === 'number') {
    const index = editingImageTarget.value
    stepImages.value[index] = { file, preview: dataUrl }
  }
  editingImageTarget.value = null
}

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
    const dataUrl = e.target?.result as string
    stepImages.value[stepIndex] = { file, preview: dataUrl }
    editingImageTarget.value = stepIndex
  }
  reader.readAsDataURL(file)
  pendingStepIndex.value = null
  ;(event.target as HTMLInputElement).value = ''
}

const openStepImageFilePicker = (index: number) => {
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
          <div ref="menuRef" class="manual-editor__menu-wrap">
            <button
              type="button"
              class="manual-editor__icon-btn"
              :class="{ active: menuOpen }"
              aria-label="メニュー"
              :disabled="menuProcessing"
              @click.stop="toggleMenu"
            >
              <v-icon icon="mdi-dots-vertical" size="18" />
            </button>
            <div v-if="menuOpen" class="manual-editor__menu">
              <button type="button" @click="showComingSoon('バックアップ')">バックアップ</button>
              <button type="button" @click="duplicateCurrentManual">下書きを複製</button>
              <button type="button" @click="showComingSoon('マニュアルを移動')">
                マニュアルを移動
              </button>
              <button type="button" @click="showComingSoon('マニュアルオーナーを変更')">
                マニュアルオーナーを変更
              </button>
              <button type="button" @click="showComingSoon('アーカイブ日を指定')">
                アーカイブ日を指定
              </button>
              <button type="button" @click="showComingSoon('アーカイブ')">アーカイブする</button>
              <div class="manual-editor__menu-divider" />
              <button
                type="button"
                class="manual-editor__menu-item--danger"
                @click="deleteCurrentManual"
              >
                削除
              </button>
            </div>
          </div>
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
            @click="scrollToPanel('cover')"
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
            @click="scrollToPanel(index)"
          >
            <div class="manual-editor__step-thumb">
              <img v-if="stepThumb(index)" :src="stepThumb(index)" alt="" />
              <v-icon v-else icon="mdi-image-outline" size="20" color="#94a3b8" />
            </div>
            <div class="manual-editor__step-meta">
              <span class="manual-editor__step-label">
                <v-progress-circular
                  v-if="generatingSteps"
                  indeterminate
                  size="12"
                  width="2"
                  color="white"
                  class="manual-editor__step-spinner"
                />
                STEP {{ i + 1 }}
              </span>
              <span class="manual-editor__step-title">{{ step.title || 'タイトル未設定' }}</span>
            </div>
          </button>
        </aside>

        <!-- 中央: 編集エリア（表紙＋全ステップを縦に表示） -->
        <main ref="mainRef" class="manual-editor__main" @scroll="handleMainScroll">
          <!-- 表紙 -->
          <div ref="coverPanelRef" class="manual-editor__panel manual-editor__panel--cover">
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
                <div
                  class="manual-editor__image-area"
                  @click="thumbnailPreview ? openThumbnailPicker() : openThumbnailFilePicker()"
                >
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

          <!-- ステップ区切り -->
          <div
            v-for="({ step, index }, i) in visibleStepEntries"
            :key="step.id ?? `step-panel-${index}`"
            class="manual-editor__step-block"
          >
            <div class="manual-editor__step-divider">
              <button type="button" class="manual-editor__step-divider-btn" aria-label="ステップを挿入">
                <v-icon icon="mdi-plus" size="16" />
              </button>
            </div>

            <div
              :ref="(el) => setStepPanelRef(index, el)"
              class="manual-editor__panel manual-editor__panel--step"
            >
              <div class="manual-editor__panel-header">
                <span class="manual-editor__panel-badge">STEP {{ i + 1 }}</span>
                <div class="manual-editor__panel-actions">
                  <button type="button" class="manual-editor__assist-btn">
                    <v-icon icon="mdi-creation" size="16" />
                    AI文章アシスト
                  </button>
                  <button type="button" class="manual-editor__delete-btn" @click="removeStepAt(index)">
                    <v-icon icon="mdi-delete-outline" size="16" />
                    削除
                  </button>
                </div>
              </div>

              <div class="manual-editor__field">
                <input
                  v-model="step.title"
                  type="text"
                  class="manual-editor__title-input"
                  placeholder="ステップタイトル"
                  maxlength="50"
                />
                <span class="manual-editor__counter">{{ step.title.length }}/50</span>
              </div>

              <div class="manual-editor__media-row">
                <div
                  class="manual-editor__image-box"
                  :class="{ 'manual-editor__image-box--video': hasVideoMode && stepClip(index) }"
                >
                  <button
                    v-if="hasVideoMode && stepClip(index)"
                    type="button"
                    class="manual-editor__image-edit-btn"
                    @click="openVideoEditor(index)"
                  >
                    <v-icon icon="mdi-movie-open-outline" size="14" />
                    動画を編集
                  </button>
                  <button
                    v-else
                    type="button"
                    class="manual-editor__image-edit-btn"
                    @click="stepThumb(index) ? openStepImagePicker(index) : openStepImageFilePicker(index)"
                  >
                    画像を編集
                  </button>

                  <StudioStepVideo
                    v-if="hasVideoMode && videoSrc && stepClip(index)"
                    :src="videoSrc"
                    :start-time="stepClip(index)!.start_time"
                    :end-time="stepClip(index)!.end_time"
                    :poster="stepThumb(index)"
                    :muted="isStepMuted(index)"
                  />
                  <div
                    v-else
                    class="manual-editor__image-area"
                    @click="stepThumb(index) ? openStepImagePicker(index) : openStepImageFilePicker(index)"
                  >
                    <img v-if="stepThumb(index)" :src="stepThumb(index)" alt="" />
                    <v-icon v-else icon="mdi-image-plus" size="40" color="#cbd5e1" />
                  </div>

                  <span
                    v-if="hasVideoMode && stepClip(index)"
                    class="manual-editor__video-time"
                  >
                    {{ formatTimeRange(stepClip(index)!.start_time, stepClip(index)!.end_time) }}
                  </span>
                </div>
                <div class="manual-editor__desc-box">
                  <textarea
                    v-model="step.description"
                    class="manual-editor__desc-input"
                    placeholder="説明を入力"
                    maxlength="200"
                  />
                  <span class="manual-editor__counter manual-editor__counter--desc">
                    {{ step.description.length }}/200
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
          <span class="manual-editor__status">変更内容を一時保存しました。</span>
          <span class="manual-editor__edited">
            下書き 最終編集：テストユーザー（{{ formatDateTime(manual.updated_at) || 'たった今' }}）
          </span>
        </div>
        <div class="manual-editor__footer-right">
          <button type="button" class="manual-editor__footer-btn" @click="preview">
            <v-icon icon="mdi-file-document-outline" size="16" />
            プレビュー
          </button>
          <button type="button" class="manual-editor__footer-btn" :disabled="saving" @click="save">
            下書き保存
          </button>
          <button type="button" class="manual-editor__update-btn" :disabled="saving" @click="save">
            {{ saving ? '公開中...' : '公開' }}
            <v-icon icon="mdi-chevron-down" size="16" />
          </button>
        </div>
      </footer>

      <StepVideoEditorModal
        v-if="editingStepIndex !== null && editingStep && editingClip && videoSrc"
        :video-src="videoSrc"
        :start-time="editingClip.start_time"
        :end-time="editingClip.end_time"
        :description="editingStep.description"
        :duration="videoDuration"
        :poster="stepThumb(editingStepIndex)"
        @close="closeVideoEditor"
        @apply="applyVideoEdit"
      />

      <ImageEditorModal
        v-if="editingImageTarget !== null"
        :image-src="editingImageSrc"
        :title="editingImageTitle"
        :description="editingImageDescription"
        :step-number="editingImageStepNumber"
        @close="closeImageEditor"
        @apply="applyImageEdit"
      />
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

.manual-editor__icon-btn.active {
  background: var(--tmb-border-light);
}

.manual-editor__menu-wrap {
  position: relative;
}

.manual-editor__menu {
  position: absolute;
  top: calc(100% + 6px);
  right: 0;
  z-index: 100;
  min-width: 220px;
  padding: 6px 0;
  border: 1px solid var(--tmb-border);
  border-radius: 8px;
  background: var(--tmb-surface);
  box-shadow: 0 12px 32px rgba(15, 23, 42, 0.14);
}

.manual-editor__menu button {
  display: block;
  width: 100%;
  padding: 10px 16px;
  border: none;
  background: transparent;
  text-align: left;
  font-size: 14px;
  color: var(--tmb-text);
  cursor: pointer;
}

.manual-editor__menu button:hover {
  background: var(--tmb-table-header-bg);
}

.manual-editor__menu-item--danger {
  color: #ef4444 !important;
}

.manual-editor__menu-divider {
  height: 1px;
  margin: 6px 0;
  background: var(--tmb-border);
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
  display: flex;
  align-items: center;
  gap: 6px;
  font-size: 10px;
  font-weight: 600;
  color: rgba(255, 255, 255, 0.55);
  margin-bottom: 2px;
}

.manual-editor__step-spinner {
  flex-shrink: 0;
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
  margin-bottom: 0;
  scroll-margin-top: 12px;
}

.manual-editor__panel--cover,
.manual-editor__panel--step {
  margin-bottom: 0;
}

.manual-editor__step-block {
  margin-bottom: 16px;
}

.manual-editor__step-divider {
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 8px 0;
  position: relative;
}

.manual-editor__step-divider::before {
  content: '';
  position: absolute;
  left: 0;
  right: 0;
  top: 50%;
  height: 1px;
  background: #c5ccd6;
}

.manual-editor__step-divider-btn {
  position: relative;
  z-index: 1;
  width: 28px;
  height: 28px;
  border: 1px solid #c5ccd6;
  border-radius: 50%;
  background: #fff;
  color: var(--tmb-text-secondary);
  cursor: pointer;
  display: inline-flex;
  align-items: center;
  justify-content: center;
}

.manual-editor__step-divider-btn:hover {
  background: var(--tmb-table-header-bg);
}

.manual-editor__image-box--video :deep(.step-video) {
  border-radius: var(--tmb-radius-sm);
}

.manual-editor__image-box--video :deep(.step-video__media) {
  aspect-ratio: 9 / 16;
  max-height: 280px;
  object-fit: contain;
  background: #0f172a;
}

.manual-editor__video-time {
  display: block;
  margin-top: 6px;
  font-size: 11px;
  color: var(--tmb-text-muted);
  text-align: center;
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
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 4px;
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
  margin-top: 8px;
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
  font-weight: 500;
  color: var(--tmb-text-secondary);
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
