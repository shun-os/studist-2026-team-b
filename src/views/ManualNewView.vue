<script setup lang="ts">
import { computed } from 'vue'
import { useRoute } from 'vue-router'
import ManualCreateWizard, { type WizardStep } from '@/components/ManualCreateWizard.vue'

const route = useRoute()

const initialStep = computed<WizardStep | undefined>(() => {
  const source = String(route.query.source || '')
  if (source === 'ai-video' || source === 'video') return 'video'
  if (source === 'ai' || source === 'pdf') return 'ai-menu'
  return undefined
})
</script>

<template>
  <ManualCreateWizard :initial-step="initialStep" />
</template>
