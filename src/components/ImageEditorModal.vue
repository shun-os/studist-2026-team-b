<script setup lang="ts">
import { computed, nextTick, onMounted, onUnmounted, ref, watch } from 'vue'
import { fetchImageAsDataUrl } from '@/utils/imageUrl'
import { annotateImage } from '@/api/studio'

type Tool =
  | 'brush'
  | 'text'
  | 'rect'
  | 'line'
  | 'arrow'
  | 'crop'
  | 'mosaic'
  | 'rotate'
  | 'flip'

const props = defineProps<{
  imageSrc?: string
  title?: string
  description?: string
  stepNumber?: number
}>()

const emit = defineEmits<{
  close: []
  apply: [dataUrl: string, file: File]
}>()

const tools: { id: Tool; icon: string; label: string }[] = [
  { id: 'brush', icon: 'mdi-brush', label: 'ブラシ' },
  { id: 'text', icon: 'mdi-format-text', label: 'テキスト' },
  { id: 'rect', icon: 'mdi-square-outline', label: '四角' },
  { id: 'line', icon: 'mdi-vector-line', label: '線' },
  { id: 'arrow', icon: 'mdi-arrow-top-right', label: '矢印' },
  { id: 'crop', icon: 'mdi-crop', label: '切り抜き' },
  { id: 'mosaic', icon: 'mdi-blur', label: 'モザイク' },
  { id: 'rotate', icon: 'mdi-rotate-right', label: '回転' },
  { id: 'flip', icon: 'mdi-flip-horizontal', label: '反転' },
]

const activeTool = ref<Tool>('brush')
const showSettings = ref(false)
const canvasRef = ref<HTMLCanvasElement | null>(null)
const fileInputRef = ref<HTMLInputElement | null>(null)
const textInputRef = ref<HTMLInputElement | null>(null)
const localSrc = ref('')
const originalSrc = ref('')
const loading = ref(false)
const loadError = ref('')
const imageReady = ref(false)
const history = ref<ImageData[]>([])
const historyIndex = ref(-1)
const strokeColor = ref('#ef4444')
const strokeWidth = ref(4)
const fontSize = ref(24)
const zoom = ref(1)
const isDrawing = ref(false)
const startPoint = ref<{ x: number; y: number } | null>(null)
const currentPoint = ref<{ x: number; y: number } | null>(null)
const textPosition = ref<{ x: number; y: number } | null>(null)
const textDraft = ref('')
const canvasWidth = ref(0)
const canvasHeight = ref(0)
const aiAnnotating = ref(false)
const aiInstruction = ref('')
const aiError = ref('')
const showAiPanel = ref(false)

const canApply = computed(() => imageReady.value && historyIndex.value >= 0)
const canUndo = computed(() => historyIndex.value > 0)
const canRedo = computed(() => historyIndex.value < history.value.length - 1)

const resolveImageDataUrl = fetchImageAsDataUrl

const pushHistory = () => {
  const canvas = canvasRef.value
  const ctx = canvas?.getContext('2d')
  if (!canvas || !ctx || canvas.width === 0 || canvas.height === 0) return
  const snapshot = ctx.getImageData(0, 0, canvas.width, canvas.height)
  history.value = history.value.slice(0, historyIndex.value + 1)
  history.value.push(snapshot)
  historyIndex.value = history.value.length - 1
}

const restoreHistory = (index: number) => {
  const canvas = canvasRef.value
  const ctx = canvas?.getContext('2d')
  const data = history.value[index]
  if (!canvas || !ctx || !data) return
  canvas.width = data.width
  canvas.height = data.height
  canvasWidth.value = data.width
  canvasHeight.value = data.height
  ctx.putImageData(data, 0, 0)
  historyIndex.value = index
}

const undo = () => {
  if (canUndo.value) restoreHistory(historyIndex.value - 1)
}

const redo = () => {
  if (canRedo.value) restoreHistory(historyIndex.value + 1)
}

const getPoint = (event: MouseEvent) => {
  const canvas = canvasRef.value
  if (!canvas) return { x: 0, y: 0 }
  const rect = canvas.getBoundingClientRect()
  const scaleX = canvas.width / rect.width
  const scaleY = canvas.height / rect.height
  return {
    x: (event.clientX - rect.left) * scaleX,
    y: (event.clientY - rect.top) * scaleY,
  }
}

const drawArrow = (
  ctx: CanvasRenderingContext2D,
  from: { x: number; y: number },
  to: { x: number; y: number },
) => {
  const head = Math.max(12, strokeWidth.value * 3)
  const angle = Math.atan2(to.y - from.y, to.x - from.x)
  ctx.beginPath()
  ctx.moveTo(from.x, from.y)
  ctx.lineTo(to.x, to.y)
  ctx.stroke()
  ctx.beginPath()
  ctx.moveTo(to.x, to.y)
  ctx.lineTo(
    to.x - head * Math.cos(angle - Math.PI / 6),
    to.y - head * Math.sin(angle - Math.PI / 6),
  )
  ctx.lineTo(
    to.x - head * Math.cos(angle + Math.PI / 6),
    to.y - head * Math.sin(angle + Math.PI / 6),
  )
  ctx.closePath()
  ctx.fill()
}

const drawPreview = () => {
  const canvas = canvasRef.value
  const ctx = canvas?.getContext('2d')
  if (!canvas || !ctx || historyIndex.value < 0) return

  restoreHistory(historyIndex.value)
  if (!startPoint.value || !currentPoint.value) return

  const from = startPoint.value
  const to = currentPoint.value
  ctx.strokeStyle = strokeColor.value
  ctx.fillStyle = strokeColor.value
  ctx.lineWidth = strokeWidth.value
  ctx.lineCap = 'round'
  ctx.lineJoin = 'round'

  if (activeTool.value === 'rect' || activeTool.value === 'crop' || activeTool.value === 'mosaic') {
    ctx.setLineDash(activeTool.value === 'crop' ? [6, 4] : [])
    ctx.strokeRect(from.x, from.y, to.x - from.x, to.y - from.y)
    ctx.setLineDash([])
  } else if (activeTool.value === 'line') {
    ctx.beginPath()
    ctx.moveTo(from.x, from.y)
    ctx.lineTo(to.x, to.y)
    ctx.stroke()
  } else if (activeTool.value === 'arrow') {
    drawArrow(ctx, from, to)
  }
}

const applyMosaic = (x: number, y: number, w: number, h: number) => {
  const canvas = canvasRef.value
  const ctx = canvas?.getContext('2d')
  if (!canvas || !ctx) return
  const left = Math.min(x, x + w)
  const top = Math.min(y, y + h)
  const width = Math.abs(w)
  const height = Math.abs(h)
  if (width < 8 || height < 8) return

  const block = 12
  const imageData = ctx.getImageData(left, top, width, height)
  for (let by = 0; by < height; by += block) {
    for (let bx = 0; bx < width; bx += block) {
      let r = 0
      let g = 0
      let b = 0
      let count = 0
      for (let py = by; py < Math.min(by + block, height); py += 1) {
        for (let px = bx; px < Math.min(bx + block, width); px += 1) {
          const i = (py * width + px) * 4
          r += imageData.data[i] ?? 0
          g += imageData.data[i + 1] ?? 0
          b += imageData.data[i + 2] ?? 0
          count += 1
        }
      }
      r = Math.round(r / count)
      g = Math.round(g / count)
      b = Math.round(b / count)
      ctx.fillStyle = `rgb(${r},${g},${b})`
      ctx.fillRect(left + bx, top + by, block, block)
    }
  }
}

const applyCrop = (x: number, y: number, w: number, h: number) => {
  const canvas = canvasRef.value
  const ctx = canvas?.getContext('2d')
  if (!canvas || !ctx) return
  const left = Math.min(x, x + w)
  const top = Math.min(y, y + h)
  const width = Math.abs(w)
  const height = Math.abs(h)
  if (width < 20 || height < 20) return

  const cropped = ctx.getImageData(left, top, width, height)
  canvas.width = width
  canvas.height = height
  canvasWidth.value = width
  canvasHeight.value = height
  ctx.putImageData(cropped, 0, 0)
  pushHistory()
}

const commitShape = () => {
  const canvas = canvasRef.value
  const ctx = canvas?.getContext('2d')
  if (!canvas || !ctx || !startPoint.value || !currentPoint.value) return

  const from = startPoint.value
  const to = currentPoint.value
  ctx.strokeStyle = strokeColor.value
  ctx.fillStyle = strokeColor.value
  ctx.lineWidth = strokeWidth.value
  ctx.lineCap = 'round'

  if (activeTool.value === 'rect') {
    ctx.strokeRect(from.x, from.y, to.x - from.x, to.y - from.y)
    pushHistory()
  } else if (activeTool.value === 'line') {
    ctx.beginPath()
    ctx.moveTo(from.x, from.y)
    ctx.lineTo(to.x, to.y)
    ctx.stroke()
    pushHistory()
  } else if (activeTool.value === 'arrow') {
    drawArrow(ctx, from, to)
    pushHistory()
  } else if (activeTool.value === 'mosaic') {
    applyMosaic(from.x, from.y, to.x - from.x, to.y - from.y)
    pushHistory()
  } else if (activeTool.value === 'crop') {
    applyCrop(from.x, from.y, to.x - from.x, to.y - from.y)
  }
}

const commitText = () => {
  const text = textDraft.value.trim()
  const pos = textPosition.value
  const canvas = canvasRef.value
  const ctx = canvas?.getContext('2d')
  if (!text || !pos || !canvas || !ctx) {
    textPosition.value = null
    textDraft.value = ''
    return
  }
  ctx.fillStyle = strokeColor.value
  ctx.font = `bold ${fontSize.value}px sans-serif`
  ctx.fillText(text, pos.x, pos.y)
  pushHistory()
  textPosition.value = null
  textDraft.value = ''
}

const cancelText = () => {
  textPosition.value = null
  textDraft.value = ''
}

const onPointerDown = (event: MouseEvent) => {
  if (!imageReady.value || textPosition.value) return
  const point = getPoint(event)

  if (activeTool.value === 'text') {
    textPosition.value = point
    textDraft.value = ''
    nextTick(() => textInputRef.value?.focus())
    return
  }

  isDrawing.value = true
  startPoint.value = point
  currentPoint.value = point

  if (activeTool.value === 'brush') {
    const ctx = canvasRef.value?.getContext('2d')
    if (ctx) {
      ctx.strokeStyle = strokeColor.value
      ctx.lineWidth = strokeWidth.value
      ctx.lineCap = 'round'
      ctx.lineJoin = 'round'
      ctx.beginPath()
      ctx.moveTo(point.x, point.y)
    }
  }
}

const onPointerMove = (event: MouseEvent) => {
  if (!isDrawing.value || !startPoint.value || textPosition.value) return
  currentPoint.value = getPoint(event)

  if (activeTool.value === 'brush') {
    const ctx = canvasRef.value?.getContext('2d')
    if (ctx && currentPoint.value) {
      ctx.lineTo(currentPoint.value.x, currentPoint.value.y)
      ctx.stroke()
    }
    return
  }

  drawPreview()
}

const onPointerUp = () => {
  if (!isDrawing.value) return
  isDrawing.value = false

  if (activeTool.value === 'brush') {
    pushHistory()
  } else if (['rect', 'line', 'arrow', 'mosaic', 'crop'].includes(activeTool.value)) {
    commitShape()
  }

  startPoint.value = null
  currentPoint.value = null
}

const transformPixels = (
  imageData: ImageData,
  mapper: (x: number, y: number, w: number, h: number) => { sx: number; sy: number },
) => {
  const w = imageData.width
  const h = imageData.height
  const out = new ImageData(w, h)
  for (let y = 0; y < h; y += 1) {
    for (let x = 0; x < w; x += 1) {
      const { sx, sy } = mapper(x, y, w, h)
      const src = (sy * w + sx) * 4
      const dest = (y * w + x) * 4
      out.data[dest] = imageData.data[src] ?? 0
      out.data[dest + 1] = imageData.data[src + 1] ?? 0
      out.data[dest + 2] = imageData.data[src + 2] ?? 0
      out.data[dest + 3] = imageData.data[src + 3] ?? 255
    }
  }
  return out
}

const rotateImage = () => {
  const canvas = canvasRef.value
  const ctx = canvas?.getContext('2d')
  if (!canvas || !ctx || historyIndex.value < 0) return

  const imageData = ctx.getImageData(0, 0, canvas.width, canvas.height)
  const w = imageData.width
  const h = imageData.height
  const rotated = new ImageData(h, w)
  for (let y = 0; y < h; y += 1) {
    for (let x = 0; x < w; x += 1) {
      const src = (y * w + x) * 4
      const dest = ((w - 1 - x) * h + y) * 4
      rotated.data[dest] = imageData.data[src] ?? 0
      rotated.data[dest + 1] = imageData.data[src + 1] ?? 0
      rotated.data[dest + 2] = imageData.data[src + 2] ?? 0
      rotated.data[dest + 3] = imageData.data[src + 3] ?? 255
    }
  }
  canvas.width = h
  canvas.height = w
  ctx.putImageData(rotated, 0, 0)
  pushHistory()
}

const flipImage = () => {
  const canvas = canvasRef.value
  const ctx = canvas?.getContext('2d')
  if (!canvas || !ctx || historyIndex.value < 0) return

  const imageData = ctx.getImageData(0, 0, canvas.width, canvas.height)
  const flipped = transformPixels(imageData, (x, y, w) => ({
    sx: w - 1 - x,
    sy: y,
  }))
  ctx.putImageData(flipped, 0, 0)
  pushHistory()
}

const drawImageToCanvas = (dataUrl: string) => {
  const canvas = canvasRef.value
  if (!canvas) return

  const img = new Image()
  img.onload = () => {
    const max = 900
    let { width, height } = img
    if (width > max || height > max) {
      const ratio = Math.min(max / width, max / height)
      width = Math.round(width * ratio)
      height = Math.round(height * ratio)
    }
    canvas.width = width
    canvas.height = height
    canvasWidth.value = width
    canvasHeight.value = height
    const ctx = canvas.getContext('2d')
    if (!ctx) return
    ctx.clearRect(0, 0, width, height)
    ctx.drawImage(img, 0, 0, width, height)
    history.value = []
    historyIndex.value = -1
    pushHistory()
    imageReady.value = true
    loading.value = false
    loadError.value = ''
  }
  img.onerror = () => {
    loading.value = false
    imageReady.value = false
    loadError.value = '画像の表示に失敗しました'
  }
  img.src = dataUrl
}

const loadSource = async (src?: string) => {
  if (!src) {
    localSrc.value = ''
    originalSrc.value = ''
    imageReady.value = false
    loading.value = false
    loadError.value = ''
    return
  }

  loading.value = true
  loadError.value = ''
  imageReady.value = false

  try {
    const dataUrl = await resolveImageDataUrl(src)
    localSrc.value = dataUrl
    originalSrc.value = dataUrl
    await nextTick()
    drawImageToCanvas(dataUrl)
  } catch (error) {
    loading.value = false
    imageReady.value = false
    loadError.value =
      error instanceof Error ? error.message : '画像の読み込みに失敗しました'
    console.error('ImageEditor load failed:', error)
  }
}

const onFileChange = (event: Event) => {
  const file = (event.target as HTMLInputElement).files?.[0]
  if (!file || !file.type.startsWith('image/')) return
  const reader = new FileReader()
  reader.onload = (e) => {
    const dataUrl = e.target?.result as string
    localSrc.value = dataUrl
    originalSrc.value = dataUrl
    nextTick(() => drawImageToCanvas(dataUrl))
  }
  reader.readAsDataURL(file)
  ;(event.target as HTMLInputElement).value = ''
}

const apply = () => {
  const canvas = canvasRef.value
  if (!canvas || !canApply.value) return
  const dataUrl = canvas.toDataURL('image/jpeg', 0.92)
  canvas.toBlob(
    (blob) => {
      if (!blob) return
      emit('apply', dataUrl, new File([blob], 'edited.jpg', { type: 'image/jpeg' }))
    },
    'image/jpeg',
    0.92,
  )
}

const canvasDataUrl = () => {
  const canvas = canvasRef.value
  if (!canvas) return localSrc.value
  return canvas.toDataURL('image/jpeg', 0.9)
}

const runAiAnnotate = async () => {
  if (!imageReady.value || aiAnnotating.value) return
  aiAnnotating.value = true
  aiError.value = ''
  try {
    const result = await annotateImage({
      imageBase64: originalSrc.value || canvasDataUrl(),
      title: props.title,
      description: props.description,
      stepNumber: props.stepNumber,
      instruction: aiInstruction.value,
    })
    if (result.image_base64) {
      localSrc.value = result.image_base64
      drawImageToCanvas(result.image_base64)
    }
  } catch (error) {
    aiError.value = error instanceof Error ? error.message : 'AI編集に失敗しました'
  } finally {
    aiAnnotating.value = false
  }
}

const selectTool = (tool: Tool) => {
  cancelText()
  if (tool === 'rotate') {
    activeTool.value = 'brush'
    rotateImage()
    return
  }
  if (tool === 'flip') {
    activeTool.value = 'brush'
    flipImage()
    return
  }
  activeTool.value = tool
  showSettings.value = false
}

watch(
  () => props.imageSrc,
  (src) => {
    loadSource(src)
  },
  { immediate: true },
)

onMounted(() => {
  window.addEventListener('mouseup', onPointerUp)
})

onUnmounted(() => {
  window.removeEventListener('mouseup', onPointerUp)
})
</script>

<template>
  <div class="image-editor" @click.self="emit('close')">
    <div class="image-editor__dialog">
      <header class="image-editor__head">
        <button type="button" class="image-editor__cancel" @click="emit('close')">キャンセル</button>
        <h2 class="image-editor__title">画像編集</h2>
        <div class="image-editor__head-actions">
          <button
            type="button"
            class="image-editor__ai"
            :disabled="!imageReady || aiAnnotating"
            @click="showAiPanel = !showAiPanel"
          >
            <v-icon icon="mdi-creation" size="16" />
            AIで強調
          </button>
          <button
            type="button"
            class="image-editor__apply"
            :disabled="!canApply"
            @click="apply"
          >
            マニュアルに反映
          </button>
        </div>
      </header>

      <div class="image-editor__body">
        <aside class="image-editor__tools">
          <button
            v-for="tool in tools"
            :key="tool.id"
            type="button"
            class="image-editor__tool"
            :class="{ active: activeTool === tool.id }"
            :title="tool.label"
            @click="selectTool(tool.id)"
          >
            <v-icon :icon="tool.icon" size="22" />
          </button>

          <div class="image-editor__tool-divider" />

          <button
            type="button"
            class="image-editor__tool"
            title="元に戻す"
            :disabled="!canUndo"
            @click="undo"
          >
            <v-icon icon="mdi-undo" size="22" />
          </button>
          <button
            type="button"
            class="image-editor__tool"
            title="やり直す"
            :disabled="!canRedo"
            @click="redo"
          >
            <v-icon icon="mdi-redo" size="22" />
          </button>
          <button
            type="button"
            class="image-editor__tool"
            :class="{ active: showSettings }"
            title="設定"
            @click="showSettings = !showSettings"
          >
            <v-icon icon="mdi-cog" size="22" />
          </button>
        </aside>

        <section class="image-editor__workspace">
          <div v-if="showAiPanel" class="image-editor__ai-panel">
            <p>写真に写っている操作対象だけを囲み・矢印で強調します。写っていない物や指の位置には付けません。</p>
            <input
              v-model="aiInstruction"
              type="text"
              placeholder="追加指示（任意）例）スタートボタンだけを囲って"
            />
            <div class="image-editor__ai-panel-actions">
              <button type="button" :disabled="aiAnnotating" @click="runAiAnnotate">
                {{ aiAnnotating ? '生成中...' : '実行' }}
              </button>
              <button type="button" @click="showAiPanel = false">閉じる</button>
            </div>
            <p v-if="aiError" class="image-editor__ai-error">{{ aiError }}</p>
          </div>
          <div v-if="showSettings" class="image-editor__settings">
            <label>
              色
              <input v-model="strokeColor" type="color" />
            </label>
            <label>
              線の太さ {{ strokeWidth }}px
              <input v-model.number="strokeWidth" type="range" min="1" max="20" />
            </label>
            <label>
              文字サイズ {{ fontSize }}px
              <input v-model.number="fontSize" type="range" min="12" max="48" />
            </label>
            <label>
              表示倍率 {{ Math.round(zoom * 100) }}%
              <input v-model.number="zoom" type="range" min="0.5" max="2" step="0.05" />
            </label>
            <button type="button" @click="fileInputRef?.click()">画像を差し替え</button>
          </div>

          <div v-if="aiAnnotating" class="image-editor__status image-editor__status--overlay">
            <v-progress-circular indeterminate color="primary" size="28" />
            <p>AIが強調箇所を描画しています...</p>
          </div>

          <div v-else-if="loading" class="image-editor__status">
            <v-progress-circular indeterminate color="primary" size="28" />
            <p>画像を読み込んでいます...</p>
          </div>

          <div v-else-if="loadError" class="image-editor__status">
            <p>{{ loadError }}</p>
            <button type="button" class="image-editor__upload" @click="fileInputRef?.click()">
              画像を選択
            </button>
          </div>

          <div v-else-if="!localSrc" class="image-editor__status">
            <p>画像がありません</p>
            <button type="button" class="image-editor__upload" @click="fileInputRef?.click()">
              画像を選択
            </button>
          </div>

          <div
            v-show="imageReady"
            class="image-editor__canvas-wrap"
            :style="{ transform: `scale(${zoom})` }"
          >
            <canvas
              ref="canvasRef"
              class="image-editor__canvas"
              @mousedown.prevent="onPointerDown"
              @mousemove="onPointerMove"
            />
            <div
              v-if="textPosition"
              class="image-editor__text-input"
              :style="{
                left: `${canvasWidth ? (textPosition.x / canvasWidth) * 100 : 0}%`,
                top: `${canvasHeight ? (textPosition.y / canvasHeight) * 100 : 0}%`,
              }"
            >
              <input
                ref="textInputRef"
                v-model="textDraft"
                type="text"
                placeholder="テキストを入力"
                @keydown.enter.prevent="commitText"
                @keydown.esc.prevent="cancelText"
              />
              <div class="image-editor__text-actions">
                <button type="button" @click="commitText">追加</button>
                <button type="button" @click="cancelText">取消</button>
              </div>
            </div>
          </div>
        </section>
      </div>

      <input
        ref="fileInputRef"
        type="file"
        accept="image/*"
        class="image-editor__file-input"
        @change="onFileChange"
      />
    </div>
  </div>
</template>

<style scoped>
.image-editor {
  position: fixed;
  inset: 0;
  z-index: 2000;
  display: flex;
  align-items: center;
  justify-content: center;
  background: rgba(15, 23, 42, 0.45);
  padding: 24px;
}

.image-editor__dialog {
  display: flex;
  flex-direction: column;
  width: min(1000px, calc(100vw - 48px));
  height: min(720px, calc(100vh - 48px));
  background: #fff;
  border-radius: 8px;
  overflow: hidden;
  box-shadow: 0 24px 48px rgba(15, 23, 42, 0.2);
}

.image-editor__head {
  display: grid;
  grid-template-columns: 1fr auto 1fr;
  align-items: center;
  height: 52px;
  padding: 0 16px;
  border-bottom: 1px solid #e5e7eb;
  flex-shrink: 0;
}

.image-editor__title {
  margin: 0;
  font-size: 15px;
  font-weight: 700;
  text-align: center;
}

.image-editor__cancel {
  justify-self: start;
  border: none;
  background: transparent;
  color: #64748b;
  font-size: 14px;
  cursor: pointer;
}

.image-editor__head-actions {
  justify-self: end;
  display: flex;
  align-items: center;
  gap: 8px;
}

.image-editor__ai {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  height: 34px;
  padding: 0 12px;
  border: 1px solid #c7d2fe;
  border-radius: 6px;
  background: #eef2ff;
  color: #4338ca;
  font-size: 13px;
  font-weight: 600;
  cursor: pointer;
}

.image-editor__ai:disabled {
  opacity: 0.45;
  cursor: default;
}

.image-editor__apply {
  height: 34px;
  padding: 0 16px;
  border: none;
  border-radius: 6px;
  background: #3b82f6;
  color: #fff;
  font-size: 13px;
  font-weight: 600;
  cursor: pointer;
}

.image-editor__apply:disabled {
  opacity: 0.45;
  cursor: default;
}

.image-editor__body {
  display: flex;
  flex: 1;
  min-height: 0;
}

.image-editor__tools {
  width: 56px;
  flex-shrink: 0;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 2px;
  padding: 10px 6px;
  background: #4b5563;
}

.image-editor__tool {
  width: 40px;
  height: 40px;
  border: none;
  border-radius: 6px;
  background: transparent;
  color: rgba(255, 255, 255, 0.85);
  cursor: pointer;
  display: inline-flex;
  align-items: center;
  justify-content: center;
}

.image-editor__tool:hover:not(:disabled),
.image-editor__tool.active {
  background: rgba(255, 255, 255, 0.16);
  color: #fff;
}

.image-editor__tool:disabled {
  opacity: 0.35;
  cursor: default;
}

.image-editor__tool-divider {
  width: 28px;
  height: 1px;
  margin: 6px 0;
  background: rgba(255, 255, 255, 0.2);
}

.image-editor__workspace {
  position: relative;
  flex: 1;
  display: flex;
  align-items: center;
  justify-content: center;
  min-width: 0;
  background: #e8edf2;
  overflow: auto;
}

.image-editor__canvas-wrap {
  position: relative;
  transform-origin: center center;
}

.image-editor__canvas {
  display: block;
  max-width: calc(100vw - 200px);
  max-height: calc(100vh - 180px);
  cursor: crosshair;
  box-shadow: 0 4px 20px rgba(15, 23, 42, 0.12);
  background: #fff;
}

.image-editor__status {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 12px;
  text-align: center;
  color: #64748b;
}

.image-editor__status--overlay {
  position: absolute;
  inset: 0;
  z-index: 4;
  background: rgba(232, 237, 242, 0.82);
}

.image-editor__ai-panel {
  position: absolute;
  top: 12px;
  left: 12px;
  z-index: 5;
  width: min(360px, calc(100% - 24px));
  padding: 12px;
  border-radius: 8px;
  background: #fff;
  box-shadow: 0 8px 24px rgba(15, 23, 42, 0.12);
  font-size: 12px;
  color: #475569;
}

.image-editor__ai-panel p {
  margin: 0 0 8px;
}

.image-editor__ai-panel input {
  width: 100%;
  height: 32px;
  padding: 0 8px;
  border: 1px solid #cbd5e1;
  border-radius: 6px;
  font-size: 12px;
}

.image-editor__ai-panel-actions {
  display: flex;
  gap: 6px;
  margin-top: 8px;
}

.image-editor__ai-panel-actions button {
  height: 30px;
  padding: 0 12px;
  border: 1px solid #cbd5e1;
  border-radius: 6px;
  background: #fff;
  cursor: pointer;
}

.image-editor__ai-panel-actions button:first-child {
  background: #4f46e5;
  border-color: #4f46e5;
  color: #fff;
}

.image-editor__ai-error {
  color: #dc2626;
  margin-top: 8px !important;
}

.image-editor__upload {
  height: 36px;
  padding: 0 18px;
  border: 1px solid #cbd5e1;
  border-radius: 6px;
  background: #fff;
  cursor: pointer;
}

.image-editor__settings {
  position: absolute;
  top: 12px;
  right: 12px;
  z-index: 2;
  display: flex;
  flex-direction: column;
  gap: 10px;
  padding: 12px;
  border-radius: 8px;
  background: #fff;
  box-shadow: 0 8px 24px rgba(15, 23, 42, 0.12);
  font-size: 12px;
  color: #475569;
  min-width: 180px;
}

.image-editor__settings label {
  display: flex;
  flex-direction: column;
  gap: 4px;
}

.image-editor__settings button {
  height: 32px;
  border: 1px solid #cbd5e1;
  border-radius: 6px;
  background: #fff;
  cursor: pointer;
}

.image-editor__text-input {
  position: absolute;
  z-index: 3;
  min-width: 180px;
  padding: 8px;
  border-radius: 6px;
  background: #fff;
  box-shadow: 0 8px 20px rgba(15, 23, 42, 0.18);
  transform: translate(-8px, -36px);
}

.image-editor__text-input input {
  width: 100%;
  padding: 6px 8px;
  border: 1px solid #cbd5e1;
  border-radius: 4px;
  font-size: 14px;
}

.image-editor__text-actions {
  display: flex;
  gap: 6px;
  margin-top: 6px;
}

.image-editor__text-actions button {
  flex: 1;
  height: 28px;
  border: 1px solid #cbd5e1;
  border-radius: 4px;
  background: #f8fafc;
  font-size: 12px;
  cursor: pointer;
}

.image-editor__file-input {
  display: none;
}
</style>
