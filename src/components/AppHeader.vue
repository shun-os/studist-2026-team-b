<script setup lang="ts">
import { useRouter } from 'vue-router'
import AppLogo from '@/components/AppLogo.vue'

const router = useRouter()

const goHome = () => {
  router.push('/manuals')
}
</script>

<template>
  <header class="tmb-header">
    <button type="button" class="tmb-header__logo" @click="goHome">
      <AppLogo :height="28" />
    </button>

    <div class="tmb-header__actions">
      <button class="tmb-icon-btn tmb-header__help" type="button" aria-label="ヘルプ">
        <v-icon icon="mdi-help-circle-outline" size="20" />
      </button>
      <button class="tmb-header__profile" type="button" aria-label="プロフィール">
        <span class="tmb-header__avatar">
          <v-icon icon="mdi-account" size="18" />
        </span>
        <v-icon icon="mdi-chevron-down" size="14" />
      </button>
    </div>
  </header>
</template>

<style scoped>
.tmb-header {
  position: relative;
  z-index: 20;
  width: 100%;
  height: var(--tmb-header-height);
  background: var(--tmb-surface);
  border-bottom: 1px solid var(--tmb-border-light);
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 0 20px 0 24px;
  flex-shrink: 0;
}

.tmb-header__logo {
  display: flex;
  align-items: center;
  padding: 0;
  border: none;
  background: transparent;
  cursor: pointer;
}

.tmb-header__actions {
  display: flex;
  align-items: center;
  gap: 8px;
}

.tmb-header__help {
  color: var(--tmb-text-secondary);
}

.tmb-header__profile {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  height: var(--tmb-icon-btn);
  padding: 0 6px 0 2px;
  border: none;
  border-radius: var(--tmb-radius-pill);
  background: transparent;
  color: var(--tmb-text-secondary);
  cursor: pointer;
  transition: background var(--tmb-duration) var(--tmb-ease);
}

.tmb-header__profile:hover {
  background: var(--tmb-border-light);
}

.tmb-header__avatar {
  width: 32px;
  height: 32px;
  border-radius: 50%;
  background: #e2e8f0;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  color: #64748b;
}
</style>
