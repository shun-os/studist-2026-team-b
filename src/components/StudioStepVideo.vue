<script setup lang="ts">
import { ref, onUnmounted, watch } from 'vue'

const props = withDefaults(
  defineProps<{
    src: string
    startTime: number
    endTime: number
    poster?: string
    muted?: boolean
  }>(),
  { muted: false },
)

const videoRef = ref<HTMLVideoElement | null>(null)
const playing = ref(false)

let onTimeUpdate: (() => void) | null = null

const cleanup = () => {
  const video = videoRef.value
  if (video && onTimeUpdate) {
    video.removeEventListener('timeupdate', onTimeUpdate)
  }
  onTimeUpdate = null
}

const syncMute = () => {
  if (videoRef.value) {
    videoRef.value.muted = props.muted
    if (!props.muted) {
      videoRef.value.volume = 1
    }
  }
}

const togglePlay = async () => {
  const video = videoRef.value
  if (!video) return

  if (playing.value) {
    video.pause()
    playing.value = false
    cleanup()
    return
  }

  try {
    syncMute()
    video.currentTime = props.startTime
    await video.play()
    playing.value = true

    onTimeUpdate = () => {
      if (video.currentTime >= props.endTime - 0.05) {
        video.pause()
        video.currentTime = props.startTime
        playing.value = false
        cleanup()
      }
    }
    video.addEventListener('timeupdate', onTimeUpdate)
  } catch {
    playing.value = false
    cleanup()
  }
}

watch(() => props.muted, syncMute)

onUnmounted(() => {
  cleanup()
  videoRef.value?.pause()
})
</script>

<template>
  <button type="button" class="step-video" @click="togglePlay">
    <video
      ref="videoRef"
      class="step-video__media"
      :src="src"
      :poster="poster"
      preload="metadata"
      :muted="muted"
      playsinline
      @loadedmetadata="syncMute"
    />
    <span class="step-video__overlay" :class="{ playing }">
      <v-icon :icon="playing ? 'mdi-pause' : 'mdi-play'" size="30" />
    </span>
  </button>
</template>

<style scoped>
.step-video {
  position: relative;
  display: block;
  width: 100%;
  padding: 0;
  border: none;
  border-radius: 10px;
  overflow: hidden;
  background: #0f172a;
  cursor: pointer;
}

.step-video__media {
  display: block;
  width: 100%;
  aspect-ratio: 16 / 9;
  object-fit: cover;
  pointer-events: none;
}

.step-video__overlay {
  position: absolute;
  inset: 0;
  display: flex;
  align-items: center;
  justify-content: center;
  background: rgba(15, 23, 42, 0.28);
  color: #fff;
  transition: background 0.2s ease;
}

.step-video__overlay.playing {
  background: rgba(15, 23, 42, 0.08);
}

.step-video:hover .step-video__overlay {
  background: rgba(15, 23, 42, 0.4);
}
</style>
