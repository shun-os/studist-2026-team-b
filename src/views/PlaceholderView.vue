<script setup lang="ts">
import { useRoute } from 'vue-router'

const route = useRoute()

const placeholders: Record<string, string> = {
  '/manuals/folders': 'フォルダ別',
  '/manuals/new-arrivals': '新着マニュアル',
  '/manuals/recent': '最近見たマニュアル',
  '/manuals/bookmarks': 'ブックマーク',
  '/manuals/backup': 'バックアップ',
  '/portal': 'ポータルページ',
  '/training': 'トレーニング',
  '/workflow/request': '承認ワークフロー（申請）',
  '/workflow/approve': '承認ワークフロー（承認）',
}

const title = placeholders[route.path] ?? '準備中'
</script>

<template>
  <div class="placeholder-page">
    <v-icon icon="mdi-hammer-wrench" size="48" color="#bdbdbd" />
    <h2>{{ title }}</h2>
    <p>このページは準備中です。</p>
  </div>
</template>

<style scoped>
.placeholder-page {
  min-height: calc(100vh - var(--tmb-header-height));
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 12px;
  background: var(--tmb-bg);
  color: var(--tmb-text-secondary);
}

.placeholder-page h2 {
  font-size: 18px;
  color: var(--tmb-text);
  margin: 0;
}

.placeholder-page p {
  font-size: 13px;
  margin: 0;
}
</style>
