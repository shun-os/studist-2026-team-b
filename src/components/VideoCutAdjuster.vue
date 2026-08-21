<script setup lang="ts">
import { computed, nextTick, onUnmounted, ref, watch } from 'vue'

export interface Clip {
  id: string
  title: string
  description: string
  start_time: number
  end_time: number
  thumbnail_base64: string
}

const props = defineProps<{
  videoSrc: string
  duration: number
  clips: Clip[]
  generating?: boolean
}>()

const emit = defineEmits<{
  cancel: []
  confirm: [clips: Clip[]]
  reset: []
}>()

const MAX_CLIPS = 50
const videoRef = ref<HTMLVideoElement | null>(null)
const playing = ref(false)
const currentTime = ref(0)
const selectedIndex = ref(0)
const muted = ref(false)
const editableClips = ref<Clip[]>([])

const cloneClips = (clips: Clip[]) => clips.map((clip) => ({ ...clip }))
const selected = computed(
  () => editableClips.value[selectedIndex.value] ?? editableClips.value[0] ?? null,
)

const formatClock = (seconds: number) => {
  const safe = Math.max(0, seconds)
  const m = Math.floor(safe / 60)
  const s = Math.floor(safe % 60)
  return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`
}

const formatRange = (start: number, end: number) =>
  `${formatClock(start)} - ${formatClock(end)}`

const seekToClip = async (index: number) => {
  selectedIndex.value = index
  const clip = editableClips.value[index]
  const video = videoRef.value
  if (!clip || !video) return
  video.currentTime = clip.start_time
  currentTime.value = clip.start_time
}

const togglePlay = async () => {
  const video = videoRef.value
  const clip = selected.value
  if (!video || !clip) return

  if (playing.value) {
    video.pause()
    playing.value = false
    return
  }

  if (video.currentTime < clip.start_time || video.currentTime >= clip.end_time - 0.05) {
    video.currentTime = clip.start_time
  }
  await video.play()
  playing.value = true
}

const onTimeUpdate = () => {
  const video = videoRef.value
  const clip = selected.value
  if (!video) return
  currentTime.value = video.currentTime
  if (clip && video.currentTime >= clip.end_time - 0.04) {
    video.pause()
    video.currentTime = clip.start_time
    playing.value = false
  }
}

const onLoaded = () => {
  const clip = selected.value
  if (videoRef.value && clip) {
    videoRef.value.currentTime = clip.start_time
  }
}

const updateClipText = (index: number, value: string) => {
  const clip = editableClips.value[index]
  if (clip) clip.description = value
}

const removeClip = (index: number) => {
  if (editableClips.value.length <= 1) return
  editableClips.value.splice(index, 1)
  selectedIndex.value = Math.min(index, editableClips.value.length - 1)
}

const mergeWithNext = (index: number) => {
  const current = editableClips.value[index]
  const next = editableClips.value[index + 1]
  if (!current || !next) return
  current.end_time = next.end_time
  current.description = [current.description, next.description].filter(Boolean).join('\n')
  current.title = current.title || next.title
  editableClips.value.splice(index + 1, 1)
}

const splitAtCurrent = () => {
  const clip = selected.value
  const video = videoRef.value
  if (!clip || !video || editableClips.value.length >= MAX_CLIPS) return
  const t = video.currentTime
  if (t <= clip.start_time + 0.4 || t >= clip.end_time - 0.4) return

  const index = selectedIndex.value
  const after: Clip = {
    id: `${Date.now()}`,
    title: clip.title,
    description: clip.description,
    start_time: t,
    end_time: clip.end_time,
    thumbnail_base64: clip.thumbnail_base64,
  }
  clip.end_time = t
  editableClips.value.splice(index + 1, 0, after)
}

const seekFromTimeline = (event: MouseEvent) => {
  const target = event.currentTarget as HTMLElement
  const rect = target.getBoundingClientRect()
  const ratio = Math.min(1, Math.max(0, (event.clientX - rect.left) / rect.width))
  const time = ratio * props.duration
  const index = editableClips.value.findIndex(
    (clip) => time >= clip.start_time && time < clip.end_time,
  )
  if (index >= 0) selectedIndex.value = index
  if (videoRef.value) {
    videoRef.value.currentTime = time
    currentTime.value = time
  }
}

const timelinePercent = computed(() =>
  props.duration > 0 ? (currentTime.value / props.duration) * 100 : 0,
)

watch(
  () => props.clips,
  async () => {
    editableClips.value = cloneClips(props.clips)
    await nextTick()
    if (selectedIndex.value >= editableClips.value.length) {
      selectedIndex.value = Math.max(0, editableClips.value.length - 1)
    }
  },
  { immediate: true, deep: true },
)

const confirmEdits = () => emit('confirm', cloneClips(editableClips.value))

onUnmounted(() => {
  videoRef.value?.pause()
})
</script>

<template>
  <div class="cutter">
    <header class="cutter__head">
      <button type="button" class="cutter__text-btn" @click="emit('cancel')">キャンセル</button>
      <h2 class="cutter__title">切り出し位置の調整</h2>
      <div class="cutter__head-right">
        <button type="button" class="cutter__text-btn" @click="emit('reset')">リセット</button>
        <button type="button" class="cutter__confirm" @click.stop="confirmEdits">確定</button>
      </div>
    </header>

    <div class="cutter__body">
      <section class="cutter__player">
        <div class="cutter__stage">
          <video
            ref="videoRef"
            class="cutter__video"
            :src="videoSrc"
            :poster="selected?.thumbnail_base64"
            :muted="muted"
            playsinline
            @timeupdate="onTimeUpdate"
            @loadedmetadata="onLoaded"
            @pause="playing = false"
            @play="playing = true"
          />
          <p v-if="selected?.description" class="cutter__caption">{{ selected.description }}</p>
        </div>

        <div class="cutter__timeline" @click="seekFromTimeline">
          <div
            v-for="(clip, index) in editableClips"
            :key="clip.id"
            class="cutter__tick"
            :class="{ active: index === selectedIndex }"
            :style="{
              left: `${(clip.start_time / duration) * 100}%`,
              width: `${((clip.end_time - clip.start_time) / duration) * 100}%`,
            }"
          >
            <img :src="clip.thumbnail_base64" alt="" />
          </div>
          <span class="cutter__playhead" :style="{ left: `${timelinePercent}%` }" />
        </div>

        <div class="cutter__controls">
          <div class="cutter__controls-left">
            <button type="button" class="cutter__icon" @click="togglePlay">
              <v-icon :icon="playing ? 'mdi-pause' : 'mdi-play'" size="22" />
            </button>
            <button type="button" class="cutter__icon" @click="muted = !muted">
              <v-icon :icon="muted ? 'mdi-volume-off' : 'mdi-volume-high'" size="20" />
            </button>
            <span class="cutter__clock">{{ formatClock(currentTime) }} / {{ formatClock(duration) }}</span>
          </div>
          <button type="button" class="cutter__split" @click="splitAtCurrent">分割</button>
        </div>
      </section>

      <aside class="cutter__list">
        <p class="cutter__count">{{ editableClips.length }}/{{ MAX_CLIPS }}</p>
        <div class="cutter__cards">
          <template v-for="(clip, index) in editableClips" :key="clip.id">
            <article
              class="cutter__card"
              :class="{ active: index === selectedIndex }"
              @click="seekToClip(index)"
            >
              <div class="cutter__card-thumb">
                <img :src="clip.thumbnail_base64" alt="" />
                <span>{{ formatRange(clip.start_time, clip.end_time) }}</span>
              </div>
              <textarea
                :value="clip.description"
                rows="3"
                @input="updateClipText(index, ($event.target as HTMLTextAreaElement).value)"
                @click.stop
              />
              <button type="button" class="cutter__trash" @click.stop="removeClip(index)">
                <v-icon icon="mdi-delete-outline" size="18" />
              </button>
            </article>
            <button
              v-if="index < editableClips.length - 1"
              type="button"
              class="cutter__merge"
              @click="mergeWithNext(index)"
            >
              <v-icon icon="mdi-arrow-collapse-vertical" size="16" />
              結合
            </button>
          </template>
        </div>
      </aside>
    </div>

    <div v-if="generating" class="cutter__ai">
      <div class="cutter__ai-card">
        <span class="cutter__ai-mascot">✦</span>
        <v-progress-circular indeterminate color="primary" size="22" width="2" />
        <p>AIで生成中...</p>
      </div>
    </div>
  </div>
</template>

<style scoped>
.cutter {
  position: relative;
  display: flex;
  flex-direction: column;
  height: min(860px, calc(100vh - 48px));
  width: min(1180px, calc(100vw - 48px));
  background: #fff;
  border-radius: 8px;
  overflow: hidden;
}

.cutter__head {
  display: grid;
  grid-template-columns: 120px 1fr 200px;
  align-items: center;
  height: 56px;
  padding: 0 16px;
  border-bottom: 1px solid #e5e7eb;
}

.cutter__title {
  margin: 0;
  font-size: 16px;
  font-weight: 700;
  text-align: center;
}

.cutter__head-right {
  display: flex;
  justify-content: flex-end;
  gap: 8px;
}

.cutter__text-btn {
  height: 34px;
  padding: 0 12px;
  border: none;
  background: transparent;
  color: #64748b;
  font-size: 13px;
  cursor: pointer;
}

.cutter__confirm {
  height: 34px;
  padding: 0 18px;
  border: none;
  border-radius: 6px;
  background: #3b82f6;
  color: #fff;
  font-size: 13px;
  font-weight: 600;
  cursor: pointer;
}

.cutter__body {
  display: grid;
  grid-template-columns: 1fr 340px;
  min-height: 0;
  flex: 1;
}

.cutter__player {
  display: flex;
  flex-direction: column;
  min-width: 0;
  padding: 16px 20px 12px;
  background: #f8fafc;
}

.cutter__stage {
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

.cutter__video {
  width: 100%;
  height: 100%;
  object-fit: contain;
  background: #000;
}

.cutter__caption {
  position: absolute;
  left: 50%;
  bottom: 24px;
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
}

.cutter__timeline {
  position: relative;
  height: 56px;
  margin-top: 12px;
  border-radius: 6px;
  background: #e2e8f0;
  overflow: hidden;
  cursor: pointer;
}

.cutter__tick {
  position: absolute;
  top: 0;
  bottom: 0;
  border-right: 1px solid rgba(255, 255, 255, 0.7);
  overflow: hidden;
}

.cutter__tick img {
  width: 100%;
  height: 100%;
  object-fit: cover;
  opacity: 0.7;
}

.cutter__tick.active {
  outline: 2px solid #60a5fa;
  outline-offset: -2px;
}

.cutter__tick.active img {
  opacity: 1;
}

.cutter__playhead {
  position: absolute;
  top: 0;
  bottom: 0;
  width: 2px;
  background: #3b82f6;
}

.cutter__controls {
  display: flex;
  align-items: center;
  justify-content: space-between;
  margin-top: 10px;
}

.cutter__controls-left {
  display: flex;
  align-items: center;
  gap: 6px;
}

.cutter__icon {
  width: 36px;
  height: 36px;
  border: none;
  background: transparent;
  color: #334155;
  cursor: pointer;
}

.cutter__clock {
  font-size: 13px;
  color: #64748b;
}

.cutter__split {
  height: 34px;
  padding: 0 16px;
  border: 1px solid #cbd5e1;
  border-radius: 999px;
  background: #fff;
  font-size: 13px;
  color: #475569;
  cursor: pointer;
}

.cutter__list {
  display: flex;
  flex-direction: column;
  min-height: 0;
  border-left: 1px solid #e5e7eb;
  background: #fff;
}

.cutter__count {
  margin: 0;
  padding: 12px 16px 8px;
  font-size: 12px;
  color: #94a3b8;
  text-align: right;
}

.cutter__cards {
  flex: 1;
  overflow: auto;
  padding: 0 12px 16px;
}

.cutter__card {
  display: grid;
  grid-template-columns: 88px 1fr 28px;
  gap: 8px;
  padding: 8px;
  border: 1px solid #e5e7eb;
  border-radius: 8px;
  background: #fff;
  cursor: pointer;
}

.cutter__card.active {
  border-color: #93c5fd;
  background: #eff6ff;
}

.cutter__card-thumb {
  position: relative;
}

.cutter__card-thumb img {
  display: block;
  width: 88px;
  height: 62px;
  object-fit: cover;
  border-radius: 4px;
  background: #0f172a;
}

.cutter__card-thumb span {
  display: block;
  margin-top: 4px;
  font-size: 10px;
  color: #64748b;
}

.cutter__card textarea {
  width: 100%;
  border: 1px solid #e2e8f0;
  border-radius: 6px;
  padding: 6px 8px;
  font-size: 12px;
  line-height: 1.5;
  resize: none;
  font-family: inherit;
}

.cutter__trash {
  align-self: start;
  border: none;
  background: transparent;
  color: #94a3b8;
  cursor: pointer;
}

.cutter__merge {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 4px;
  width: 100%;
  height: 28px;
  margin: 4px 0;
  border: none;
  background: transparent;
  color: #64748b;
  font-size: 11px;
  cursor: pointer;
}

.cutter__ai {
  position: absolute;
  inset: 0;
  display: flex;
  align-items: center;
  justify-content: center;
  background: rgba(15, 23, 42, 0.18);
}

.cutter__ai-card {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 10px;
  min-width: 220px;
  padding: 28px 32px;
  border-radius: 12px;
  background: #fff;
  box-shadow: 0 18px 40px rgba(15, 23, 42, 0.18);
}

.cutter__ai-mascot {
  font-size: 28px;
  color: #3b82f6;
}

.cutter__ai-card p {
  margin: 0;
  font-size: 14px;
  font-weight: 600;
}
</style>
