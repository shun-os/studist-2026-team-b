<script setup lang="ts">
import logoUrl from '@/assets/image/logo_tmb-BbHoqjss.svg'

withDefaults(defineProps<{ height?: number }>(), { height: 22 })
</script>

<template>
  <img
    :src="logoUrl"
    alt="Teachme Biz"
    class="app-logo"
    :style="{ height: `${height}px` }"
  />
</template>

<style scoped>
.app-logo {
  display: block;
  width: auto;
  max-width: 180px;
  object-fit: contain;
}
</style>
