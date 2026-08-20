<script setup lang="ts">
import { ref, computed, onBeforeUnmount } from 'vue'
import AiAtomIcon from '@/components/AiAtomIcon.vue'
import { annotateImage, fileToBase64, type Annotation } from '@/api/imageAnnotation'
import { validateImageFile } from '@/utils/file'

const imagePreviewUrl = ref('')
const imageBase64 = ref('')
const imageMediaType = ref('')
const stepDescription = ref('')

const naturalWidth = ref(0)
const naturalHeight = ref(0)

const sending = ref(false)
const resultReceived = ref(false)
const annotations = ref<Annotation[]>([])
const reason = ref('')
const errorMessage = ref('')

const hasImage = computed(() => !!imagePreviewUrl.value)
const strokeWidth = computed(() => Math.max(naturalWidth.value, naturalHeight.value) * 0.006)
const fontSize = computed(() => Math.max(naturalWidth.value, naturalHeight.value) * 0.035)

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
    errorMessage.value = validationError
    return
  }
  revokeImagePreviewUrl()
  imagePreviewUrl.value = URL.createObjectURL(file)
  const { base64, mediaType } = await fileToBase64(file)
  imageBase64.value = base64
  imageMediaType.value = mediaType
  resultReceived.value = false
  annotations.value = []
  reason.value = ''
  errorMessage.value = ''
}

const onImageLoad = (e: Event) => {
  const img = e.target as HTMLImageElement
  naturalWidth.value = img.naturalWidth
  naturalHeight.value = img.naturalHeight
}

const startEdit = async () => {
  if (!imageBase64.value || sending.value) return
  sending.value = true
  errorMessage.value = ''

  try {
    const result = await annotateImage({
      imageBase64: imageBase64.value,
      imageMediaType: imageMediaType.value,
      stepDescription: stepDescription.value,
    })
    annotations.value = result.annotations
    reason.value = result.reason
  } catch (e) {
    annotations.value = []
    reason.value = ''
    errorMessage.value = e instanceof Error ? e.message : '画像編集に失敗しました。'
  } finally {
    resultReceived.value = true
    sending.value = false
  }
}

const reset = () => {
  revokeImagePreviewUrl()
  imageBase64.value = ''
  imageMediaType.value = ''
  stepDescription.value = ''
  naturalWidth.value = 0
  naturalHeight.value = 0
  annotations.value = []
  reason.value = ''
  errorMessage.value = ''
  resultReceived.value = false
}

onBeforeUnmount(revokeImagePreviewUrl)
</script>

<template>
  <div class="img-edit">
    <div class="img-edit__panel">
      <AiAtomIcon :size="56" class="img-edit__icon" />
      <p class="img-edit__text">
        マニュアルのステップ画像をアップロードすると、AIが操作場所に矢印・囲み・説明文字を提案します。<br />
        <span class="img-edit__note"
          >（ダミー実装のため、実際の画像描画はブラウザ側でのSVG重ね書きで再現しています）</span
        >
      </p>

      <label class="img-edit__file-button">
        <input type="file" accept="image/jpeg,image/png,image/webp" @change="onFileSelected" />
        画像を選択
      </label>

      <p v-if="errorMessage && !resultReceived" class="img-edit__error">{{ errorMessage }}</p>

      <div v-if="hasImage" class="img-edit__canvas">
        <img
          :src="imagePreviewUrl"
          alt=""
          class="img-edit__image"
          @load="onImageLoad"
        />
        <svg
          v-if="naturalWidth > 0"
          class="img-edit__overlay"
          :viewBox="`0 0 ${naturalWidth} ${naturalHeight}`"
          preserveAspectRatio="none"
        >
          <defs>
            <marker
              id="img-edit-arrowhead"
              markerWidth="8"
              markerHeight="8"
              refX="6"
              refY="4"
              orient="auto"
            >
              <path d="M0,0 L8,4 L0,8 Z" fill="#ef4444" />
            </marker>
          </defs>

          <template v-for="(a, i) in annotations" :key="i">
            <g v-if="a.type === 'rectangle' && a.width && a.height">
              <rect
                :x="(a.x ?? 0) * naturalWidth"
                :y="(a.y ?? 0) * naturalHeight"
                :width="a.width * naturalWidth"
                :height="a.height * naturalHeight"
                class="img-edit__rect"
                :stroke-width="strokeWidth"
              />
              <text
                v-if="a.label"
                :x="(a.x ?? 0) * naturalWidth"
                :y="(a.y ?? 0) * naturalHeight - fontSize * 0.4"
                :font-size="fontSize"
                class="img-edit__label"
              >
                {{ a.label }}
              </text>
            </g>

            <line
              v-else-if="a.type === 'arrow' && a.from && a.to"
              :x1="a.from[0] * naturalWidth"
              :y1="a.from[1] * naturalHeight"
              :x2="a.to[0] * naturalWidth"
              :y2="a.to[1] * naturalHeight"
              class="img-edit__arrow"
              :stroke-width="strokeWidth"
              marker-end="url(#img-edit-arrowhead)"
            />

            <text
              v-else-if="a.type === 'text' && a.text"
              :x="(a.x ?? 0) * naturalWidth"
              :y="(a.y ?? 0) * naturalHeight"
              :font-size="fontSize"
              class="img-edit__text-annotation"
            >
              {{ a.text }}
            </text>
          </template>
        </svg>
      </div>

      <textarea
        v-if="hasImage && !resultReceived"
        v-model="stepDescription"
        class="img-edit__description"
        rows="2"
        placeholder="このステップの説明（任意）例: 柔軟剤を投入口に入れる"
      />

      <button
        v-if="hasImage && !resultReceived"
        type="button"
        class="img-edit__start-button"
        :disabled="sending"
        @click="startEdit"
      >
        {{ sending ? '解析中…' : '編集する' }}
      </button>

      <template v-if="resultReceived">
        <p v-if="errorMessage" class="img-edit__error">{{ errorMessage }}</p>
        <template v-else>
          <p v-if="annotations.length === 0" class="img-edit__unknown">
            うまく注釈を作れませんでした{{ reason ? `：${reason}` : '' }}
          </p>
          <p v-else class="img-edit__reason">{{ reason }}</p>
        </template>

        <button type="button" class="img-edit__reset" @click="reset">別の画像で試す</button>
      </template>

      <p class="img-edit__disclaimer">
        AIの提案は不正確な場合があるため、実際にマニュアルへ使う前に内容をご確認ください。
      </p>
    </div>
  </div>
</template>

<style scoped>
.img-edit {
  min-height: calc(100vh - var(--tmb-header-height));
  background: #f0f2f5;
  padding: 32px 24px;
  display: flex;
  justify-content: center;
}

.img-edit__panel {
  width: 100%;
  max-width: 640px;
  display: flex;
  flex-direction: column;
  align-items: center;
  text-align: center;
}

.img-edit__icon {
  margin-bottom: 16px;
}

.img-edit__text {
  margin: 0 0 20px;
  font-size: 15px;
  line-height: 1.6;
  color: var(--tmb-text);
}

.img-edit__note {
  font-size: 12px;
  color: var(--tmb-text-muted);
}

.img-edit__file-button {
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

.img-edit__file-button input {
  display: none;
}

.img-edit__canvas {
  position: relative;
  width: 100%;
  max-width: 480px;
  margin-bottom: 16px;
  border-radius: var(--tmb-radius-md);
  overflow: hidden;
  box-shadow: var(--tmb-shadow-sm);
  line-height: 0;
}

.img-edit__image {
  display: block;
  width: 100%;
  height: auto;
}

.img-edit__overlay {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
}

.img-edit__rect {
  fill: rgba(239, 68, 68, 0.08);
  stroke: #ef4444;
}

.img-edit__label {
  fill: #ef4444;
  font-weight: 700;
}

.img-edit__arrow {
  stroke: #ef4444;
  fill: none;
}

.img-edit__text-annotation {
  fill: #b91c1c;
  font-weight: 700;
  paint-order: stroke;
  stroke: #fff;
  stroke-width: 3;
}

.img-edit__description {
  width: 100%;
  max-width: 480px;
  padding: 12px 16px;
  margin-bottom: 16px;
  border: 1px solid var(--tmb-border);
  border-radius: var(--tmb-radius-md);
  background: var(--tmb-surface);
  font-size: 14px;
  font-family: inherit;
  color: var(--tmb-text);
  resize: vertical;
  outline: none;
}

.img-edit__description:focus {
  border-color: var(--tmb-blue);
}

.img-edit__start-button {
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

.img-edit__start-button:disabled {
  opacity: 0.5;
  cursor: default;
}

.img-edit__reason,
.img-edit__unknown,
.img-edit__error {
  max-width: 480px;
  margin: 0 0 16px;
  font-size: 13px;
  line-height: 1.6;
  color: var(--tmb-text-secondary);
}

.img-edit__error {
  color: #b91c1c;
}

.img-edit__reset {
  padding: 10px 20px;
  margin-bottom: 16px;
  border: 1px solid var(--tmb-border);
  border-radius: var(--tmb-radius-pill);
  background: var(--tmb-surface);
  font-size: 13px;
  color: var(--tmb-text-secondary);
  cursor: pointer;
}

.img-edit__reset:hover {
  background: var(--tmb-table-header-bg);
  color: var(--tmb-text);
}

.img-edit__disclaimer {
  max-width: 480px;
  margin: 0;
  font-size: 11px;
  line-height: 1.7;
  color: var(--tmb-text-muted);
}
</style>
