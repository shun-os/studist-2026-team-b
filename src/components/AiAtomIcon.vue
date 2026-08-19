<template>
  <svg
    class="ai-atom-icon"
    :width="size"
    :height="size"
    viewBox="0 0 48 48"
    fill="none"
    xmlns="http://www.w3.org/2000/svg"
  >
    <defs>
      <linearGradient id="ai-grad-1" x1="0%" y1="0%" x2="100%" y2="100%">
        <stop offset="0%" stop-color="#7c4dff" />
        <stop offset="100%" stop-color="#448aff" />
      </linearGradient>
      <linearGradient id="ai-grad-2" x1="100%" y1="0%" x2="0%" y2="100%">
        <stop offset="0%" stop-color="#ff6d00" />
        <stop offset="100%" stop-color="#ffab40" />
      </linearGradient>
      <linearGradient id="ai-grad-3" x1="50%" y1="0%" x2="50%" y2="100%">
        <stop offset="0%" stop-color="#00bcd4" />
        <stop offset="100%" stop-color="#4dd0e1" />
      </linearGradient>
    </defs>
    <ellipse cx="24" cy="24" rx="20" ry="8" stroke="url(#ai-grad-1)" stroke-width="2.5" transform="rotate(-30 24 24)" />
    <ellipse cx="24" cy="24" rx="20" ry="8" stroke="url(#ai-grad-2)" stroke-width="2.5" transform="rotate(30 24 24)" />
    <ellipse cx="24" cy="24" rx="20" ry="8" stroke="url(#ai-grad-3)" stroke-width="2.5" transform="rotate(90 24 24)" />
    <circle cx="24" cy="24" r="4" fill="url(#ai-grad-1)" />
  </svg>
</template>

<script setup lang="ts">
withDefaults(defineProps<{ size?: number }>(), { size: 48 })
</script>

<style scoped>
.ai-atom-icon {
  display: block;
  flex-shrink: 0;
}
</style>
