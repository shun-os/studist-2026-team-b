<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'

export interface StepVideoEditResult {
  start_time: number
  end_time: number
  description: string
  remove_audio: boolean
}

const props = defineProps<{
  videoSrc: string
  startTime: number
  endTime: number
  description: string
  duration: number
  poster?: string
}>()

const emit = defineEmits<{
  close: []
  apply: [result: StepVideoEditResult]
}>()

type Tool = 'trim' | 'marking' | 'subtitle'

const MIN_CLIP = 0.5
const activeTool = ref<Tool>('trim')
const localStart = ref(props.startTime)
const localEnd = ref(props.endTime)
const localDescription = ref(props.description)
const removeAudio = ref(false)
const muted = ref(false)
const playing = ref(false)
const currentTime = ref(props.startTime)
const timelineZoom = ref(1)
const videoRef = ref<HTMLVideoElement | null>(null)
const internalDuration = ref(0)
const dragging = ref<'start' | 'end' | null>(null)

const clipDuration = computed(() => Math.max(localEnd.value - localStart.value, 0))

const formatTime = (seconds: number, withMs = false) => {
  const safe = Math.max(0, seconds)
  const m = Math.floor(safe / 60)
  const s = Math.floor(safe % 60)
  const ms = Math.floor((safe % 1) * 100)
  if (withMs) {
    return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}.${String(ms).padStart(2, '0')}`
  }
  return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`
}

const timelineMarkers = computed(() => {
  const span = clipDuration.value || 1
  const count = 4
  return Array.from({ length: count }, (_, i) => localStart.value + (span / (count - 1)) * i)
})

const playheadPercent = computed(() => {
  if (clipDuration.value <= 0) return 0
  return ((currentTime.value - localStart.value) / clipDuration.value) * 100
})

const syncVideoMute = () => {
  if (videoRef.value) {
    videoRef.value.muted = muted.value || removeAudio.value
  }
}

const seekTo = (time: number) => {
  const clamped = Math.min(localEnd.value - 0.05, Math.max(localStart.value, time))
  currentTime.value = clamped
  if (videoRef.value) videoRef.value.currentTime = clamped
}

const togglePlay = async () => {
  const video = videoRef.value
  if (!video) return

  if (playing.value) {
    video.pause()
    playing.value = false
    return
  }

  if (video.currentTime < localStart.value || video.currentTime >= localEnd.value - 0.05) {
    seekTo(localStart.value)
  }
  syncVideoMute()
  try {
    await video.play()
    playing.value = true
  } catch {
    playing.value = false
  }
}

const onTimeUpdate = () => {
  const video = videoRef.value
  if (!video) return
  currentTime.value = video.currentTime
  if (video.currentTime >= localEnd.value - 0.04) {
    video.pause()
    seekTo(localStart.value)
    playing.value = false
  }
}

const onLoaded = () => {
  if (videoRef.value && props.duration <= 0) {
    internalDuration.value = videoRef.value.duration
  }
  seekTo(localStart.value)
  syncVideoMute()
}

const effectiveDuration = computed(() =>
  props.duration > 0 ? props.duration : internalDuration.value || localEnd.value,
)

const onTimelineClick = (event: MouseEvent) => {
  const target = event.currentTarget as HTMLElement
  const rect = target.getBoundingClientRect()
  const ratio = Math.min(1, Math.max(0, (event.clientX - rect.left) / rect.width))
  seekTo(localStart.value + ratio * clipDuration.value)
}

const startDrag = (handle: 'start' | 'end', event: MouseEvent) => {
  if (activeTool.value !== 'trim') return
  dragging.value = handle
  event.preventDefault()
}

const onDragMove = (event: MouseEvent) => {
  if (!dragging.value) return
  const track = document.querySelector('.step-video-editor__filmstrip') as HTMLElement | null
  if (!track) return

  const rect = track.getBoundingClientRect()
  const ratio = Math.min(1, Math.max(0, (event.clientX - rect.left) / rect.width))
  const time = localStart.value + ratio * clipDuration.value

  if (dragging.value === 'start') {
    localStart.value = Math.min(time, localEnd.value - MIN_CLIP)
  } else {
    localEnd.value = Math.max(time, localStart.value + MIN_CLIP)
  }
  localEnd.value = Math.min(localEnd.value, effectiveDuration.value)
  localStart.value = Math.max(0, localStart.value)
}

const stopDrag = () => {
  dragging.value = null
}

const apply = () => {
  emit('apply', {
    start_time: Number(localStart.value.toFixed(2)),
    end_time: Number(localEnd.value.toFixed(2)),
    description: localDescription.value,
    remove_audio: removeAudio.value,
  })
}

watch(removeAudio, syncVideoMute)
watch(muted, syncVideoMute)

onMounted(() => {
  window.addEventListener('mousemove', onDragMove)
  window.addEventListener('mouseup', stopDrag)
})

onUnmounted(() => {
  window.removeEventListener('mousemove', onDragMove)
  window.removeEventListener('mouseup', stopDrag)
  videoRef.value?.pause()
})
</script>

<template>
  <div class="step-video-editor" @click.self="emit('close')">
    <div class="step-video-editor__dialog">
      <header class="step-video-editor__head">
        <button type="button" class="step-video-editor__cancel" @click="emit('close')">
          キャンセル
        </button>
        <h2 class="step-video-editor__title">動画編集</h2>
        <div class="step-video-editor__head-actions">
          <button type="button" class="step-video-editor__preview" @click="togglePlay">
            <v-icon icon="mdi-play-circle-outline" size="18" />
            プレビュー
          </button>
          <button type="button" class="step-video-editor__apply" @click="apply">
            マニュアルに反映
          </button>
        </div>
      </header>

      <div class="step-video-editor__body">
        <aside class="step-video-editor__tools">
          <button
            type="button"
            class="step-video-editor__tool"
            :class="{ active: activeTool === 'trim' }"
            @click="activeTool = 'trim'"
          >
            <v-icon icon="mdi-content-cut" size="22" />
            <span>区間削除</span>
          </button>
          <button
            type="button"
            class="step-video-editor__tool"
            :class="{ active: activeTool === 'marking' }"
            @click="activeTool = 'marking'"
          >
            <v-icon icon="mdi-map-marker-outline" size="22" />
            <span>マーキング</span>
          </button>
          <button
            type="button"
            class="step-video-editor__tool"
            :class="{ active: activeTool === 'subtitle' }"
            @click="activeTool = 'subtitle'"
          >
            <v-icon icon="mdi-subtitles-outline" size="22" />
            <span>字幕</span>
          </button>

          <label class="step-video-editor__mute-check">
            <input v-model="removeAudio" type="checkbox" />
            音声を削除する
          </label>
        </aside>

        <section class="step-video-editor__main">
          <div class="step-video-editor__stage">
            <video
              ref="videoRef"
              class="step-video-editor__video"
              :src="videoSrc"
              :poster="poster"
              playsinline
              :muted="muted || removeAudio"
              @timeupdate="onTimeUpdate"
              @loadedmetadata="onLoaded"
              @pause="playing = false"
              @play="playing = true"
              @click="togglePlay"
            />
            <p v-if="localDescription" class="step-video-editor__caption">{{ localDescription }}</p>
          </div>

          <div class="step-video-editor__timeline-wrap">
            <div class="step-video-editor__markers">
              <span v-for="(marker, i) in timelineMarkers" :key="i">
                {{ formatTime(marker, true) }}
              </span>
            </div>

            <div
              v-if="activeTool === 'subtitle'"
              class="step-video-editor__subtitle-track"
            >
              <v-icon icon="mdi-subtitles-outline" size="16" />
              <input
                v-model="localDescription"
                type="text"
                class="step-video-editor__subtitle-input"
                placeholder="字幕を入力"
              />
            </div>
            <div v-else class="step-video-editor__subtitle-track step-video-editor__subtitle-track--readonly">
              <v-icon icon="mdi-subtitles-outline" size="16" />
              <span>{{ localDescription || '字幕なし' }}</span>
            </div>

            <div
              class="step-video-editor__filmstrip"
              :style="{ transform: `scaleX(${timelineZoom})`, transformOrigin: 'left center' }"
              @click="onTimelineClick"
            >
              <div class="step-video-editor__filmstrip-inner">
                <img v-if="poster" :src="poster" alt="" class="step-video-editor__thumb" />
                <div
                  v-if="activeTool === 'trim'"
                  class="step-video-editor__trim-handle start"
                  :style="{ left: '0%' }"
                  @mousedown="startDrag('start', $event)"
                />
                <div
                  v-if="activeTool === 'trim'"
                  class="step-video-editor__trim-handle end"
                  :style="{ left: '100%' }"
                  @mousedown="startDrag('end', $event)"
                />
                <span class="step-video-editor__playhead" :style="{ left: `${playheadPercent}%` }" />
              </div>
            </div>

            <div class="step-video-editor__controls">
              <div class="step-video-editor__controls-left">
                <button type="button" class="step-video-editor__icon-btn" @click="togglePlay">
                  <v-icon :icon="playing ? 'mdi-pause' : 'mdi-play'" size="22" />
                </button>
                <button
                  type="button"
                  class="step-video-editor__icon-btn"
                  :disabled="removeAudio"
                  @click="muted = !muted"
                >
                  <v-icon :icon="muted || removeAudio ? 'mdi-volume-off' : 'mdi-volume-high'" size="20" />
                </button>
                <span class="step-video-editor__clock">
                  {{ formatTime(currentTime - localStart) }} / {{ formatTime(clipDuration) }}
                </span>
              </div>
              <div class="step-video-editor__zoom">
                <v-icon icon="mdi-magnify-minus-outline" size="18" />
                <input v-model.number="timelineZoom" type="range" min="1" max="3" step="0.1" />
                <v-icon icon="mdi-magnify-plus-outline" size="18" />
              </div>
            </div>
          </div>

          <p v-if="activeTool === 'marking'" class="step-video-editor__hint">
            再生位置にマーカーを追加できます（デモ）
          </p>
          <p v-else-if="activeTool === 'trim'" class="step-video-editor__hint">
            タイムライン端のハンドルをドラッグして区間をトリミングできます
          </p>
        </section>
      </div>
    </div>
  </div>
</template>

<style scoped>
.step-video-editor {
  position: fixed;
  inset: 0;
  z-index: 2000;
  display: flex;
  align-items: center;
  justify-content: center;
  background: rgba(15, 23, 42, 0.45);
  padding: 24px;
}

.step-video-editor__dialog {
  display: flex;
  flex-direction: column;
  width: min(1100px, calc(100vw - 48px));
  height: min(760px, calc(100vh - 48px));
  background: #fff;
  border-radius: 8px;
  overflow: hidden;
  box-shadow: 0 24px 48px rgba(15, 23, 42, 0.2);
}

.step-video-editor__head {
  display: grid;
  grid-template-columns: 1fr auto 1fr;
  align-items: center;
  height: 52px;
  padding: 0 16px;
  border-bottom: 1px solid #e5e7eb;
  flex-shrink: 0;
}

.step-video-editor__title {
  margin: 0;
  font-size: 15px;
  font-weight: 700;
  text-align: center;
}

.step-video-editor__cancel {
  justify-self: start;
  border: none;
  background: transparent;
  color: #64748b;
  font-size: 14px;
  cursor: pointer;
}

.step-video-editor__head-actions {
  justify-self: end;
  display: flex;
  gap: 10px;
}

.step-video-editor__preview {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  height: 34px;
  padding: 0 14px;
  border: 1px solid #cbd5e1;
  border-radius: 6px;
  background: #fff;
  color: #334155;
  font-size: 13px;
  cursor: pointer;
}

.step-video-editor__apply {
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

.step-video-editor__body {
  display: flex;
  flex: 1;
  min-height: 0;
}

.step-video-editor__tools {
  width: 88px;
  flex-shrink: 0;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 4px;
  padding: 12px 8px;
  border-right: 1px solid #e5e7eb;
  background: #f8fafc;
}

.step-video-editor__tool {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 4px;
  width: 72px;
  padding: 10px 4px;
  border: none;
  border-radius: 8px;
  background: transparent;
  color: #64748b;
  font-size: 11px;
  cursor: pointer;
}

.step-video-editor__tool.active {
  background: #e0f2fe;
  color: #0284c7;
}

.step-video-editor__mute-check {
  margin-top: auto;
  display: flex;
  align-items: flex-start;
  gap: 6px;
  font-size: 10px;
  color: #64748b;
  line-height: 1.4;
  cursor: pointer;
}

.step-video-editor__mute-check input {
  margin-top: 2px;
}

.step-video-editor__main {
  flex: 1;
  display: flex;
  flex-direction: column;
  min-width: 0;
  padding: 16px 20px;
  background: #f1f5f9;
}

.step-video-editor__stage {
  position: relative;
  flex: 1;
  min-height: 0;
  display: flex;
  align-items: center;
  justify-content: center;
  background: #111827;
  border-radius: 8px;
  overflow: hidden;
}

.step-video-editor__video {
  max-width: 100%;
  max-height: 100%;
  object-fit: contain;
  cursor: pointer;
}

.step-video-editor__caption {
  position: absolute;
  left: 50%;
  bottom: 20px;
  transform: translateX(-50%);
  max-width: 80%;
  margin: 0;
  padding: 8px 14px;
  border-radius: 4px;
  background: rgba(15, 23, 42, 0.78);
  color: #fff;
  font-size: 14px;
  line-height: 1.5;
  text-align: center;
  pointer-events: none;
}

.step-video-editor__timeline-wrap {
  margin-top: 12px;
  flex-shrink: 0;
}

.step-video-editor__markers {
  display: flex;
  justify-content: space-between;
  margin-bottom: 4px;
  font-size: 11px;
  color: #94a3b8;
}

.step-video-editor__subtitle-track {
  display: flex;
  align-items: center;
  gap: 8px;
  height: 36px;
  padding: 0 10px;
  margin-bottom: 4px;
  border-radius: 4px;
  background: #86efac;
  color: #14532d;
  font-size: 13px;
}

.step-video-editor__subtitle-track--readonly span {
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.step-video-editor__subtitle-input {
  flex: 1;
  border: none;
  background: transparent;
  font-size: 13px;
  color: #14532d;
  outline: none;
}

.step-video-editor__filmstrip {
  position: relative;
  height: 56px;
  border-radius: 4px;
  overflow: hidden;
  background: #cbd5e1;
  cursor: pointer;
}

.step-video-editor__filmstrip-inner {
  position: relative;
  width: 100%;
  height: 100%;
}

.step-video-editor__thumb {
  width: 100%;
  height: 100%;
  object-fit: cover;
  opacity: 0.85;
}

.step-video-editor__trim-handle {
  position: absolute;
  top: 0;
  bottom: 0;
  width: 8px;
  margin-left: -4px;
  background: #3b82f6;
  cursor: ew-resize;
  z-index: 2;
}

.step-video-editor__trim-handle.start {
  border-radius: 4px 0 0 4px;
}

.step-video-editor__trim-handle.end {
  border-radius: 0 4px 4px 0;
}

.step-video-editor__playhead {
  position: absolute;
  top: 0;
  bottom: 0;
  width: 2px;
  margin-left: -1px;
  background: #ef4444;
  z-index: 3;
  pointer-events: none;
}

.step-video-editor__controls {
  display: flex;
  align-items: center;
  justify-content: space-between;
  margin-top: 8px;
}

.step-video-editor__controls-left {
  display: flex;
  align-items: center;
  gap: 4px;
}

.step-video-editor__icon-btn {
  width: 36px;
  height: 36px;
  border: none;
  background: transparent;
  color: #334155;
  cursor: pointer;
}

.step-video-editor__icon-btn:disabled {
  opacity: 0.4;
  cursor: default;
}

.step-video-editor__clock {
  font-size: 13px;
  color: #64748b;
}

.step-video-editor__zoom {
  display: flex;
  align-items: center;
  gap: 8px;
  color: #64748b;
}

.step-video-editor__zoom input {
  width: 120px;
}

.step-video-editor__hint {
  margin: 8px 0 0;
  font-size: 12px;
  color: #94a3b8;
}
</style>
