<script setup lang="ts">
import { computed } from 'vue'
import { useRoute } from 'vue-router'
import AppSidebar from '@/components/AppSidebar.vue'
import AppHeader from '@/components/AppHeader.vue'

const route = useRoute()

// マニュアル閲覧・編集は専用フルスクリーンレイアウト
const isFullPageView = computed(
  () =>
    route.name === 'manual' ||
    route.name === 'manual-edit' ||
    route.name === 'manual-new',
)
</script>

<template>
  <v-app class="tmb-app">
    <div v-if="isFullPageView" class="tmb-fullpage-layout">
      <router-view />
    </div>
    <div v-else class="tmb-layout">
      <AppHeader />
      <div class="tmb-body">
        <AppSidebar />
        <main class="tmb-content">
          <router-view />
        </main>
      </div>
    </div>
  </v-app>
</template>

<style scoped>
.tmb-app {
  background: var(--tmb-bg) !important;
}

:deep(.v-application__wrap) {
  min-height: 100vh;
}

.tmb-layout {
  display: flex;
  flex-direction: column;
  min-height: 100vh;
}

.tmb-body {
  display: flex;
  flex: 1;
  min-height: 0;
  overflow: hidden;
}

.tmb-content {
  flex: 1;
  overflow: auto;
  background: var(--tmb-bg);
  min-width: 0;
}

.tmb-fullpage-layout {
  min-height: 100vh;
}
</style>
