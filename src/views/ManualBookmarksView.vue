<script setup lang="ts">
import { ref, computed, onMounted } from 'vue'
import { useRouter } from 'vue-router'
import { getBookmarkedManuals } from '@/api/engagement'
import type { ManualSummary } from '@/api/manuals'

const router = useRouter()
const manuals = ref<ManualSummary[]>([])
const loading = ref(true)

onMounted(async () => {
  loading.value = true
  try {
    manuals.value = await getBookmarkedManuals()
  } catch (error) {
    console.error('Failed to load bookmarks:', error)
  } finally {
    loading.value = false
  }
})

const formatDateTime = (dateStr: string): string => {
  const date = new Date(dateStr)
  const y = date.getFullYear()
  const m = String(date.getMonth() + 1).padStart(2, '0')
  const d = String(date.getDate()).padStart(2, '0')
  const h = String(date.getHours()).padStart(2, '0')
  const min = String(date.getMinutes()).padStart(2, '0')
  return `${y}/${m}/${d} ${h}:${min}`
}

const folderName = (manual: ManualSummary): string => manual.tags[0]?.name ?? '未分類'

const navigateToManual = (id: number) => router.push(`/manuals/${id}`)
</script>

<template>
  <div class="tmb-page bookmarks">
    <div class="tmb-page__inner">
      <nav class="tmb-page__breadcrumb" aria-label="パンくず">
        <span>マニュアル</span>
        <v-icon icon="mdi-chevron-right" size="14" />
        <span class="tmb-page__breadcrumb-current">ブックマーク</span>
      </nav>

      <h1 class="bookmarks__title">ブックマーク</h1>
      <p class="bookmarks__count">マニュアル：{{ manuals.length }}</p>

      <div v-if="loading" class="bookmarks__loading">
        <v-progress-circular indeterminate color="primary" size="32" />
      </div>

      <div v-else-if="manuals.length > 0" class="bookmarks__list">
        <button
          v-for="manual in manuals"
          :key="manual.id"
          type="button"
          class="bookmarks__item"
          @click="navigateToManual(manual.id)"
        >
          <div class="bookmarks__thumb">
            <img v-if="manual.thumbnail_url" :src="manual.thumbnail_url" :alt="manual.title" />
            <v-icon v-else icon="mdi-image-outline" size="28" color="#bdbdbd" />
          </div>
          <div class="bookmarks__info">
            <div class="bookmarks__name">{{ manual.title }}</div>
            <div class="bookmarks__meta">
              <v-icon icon="mdi-folder-outline" size="15" />
              {{ folderName(manual) }}
              <span class="bookmarks__sep">·</span>
              {{ formatDateTime(manual.updated_at) }}
            </div>
          </div>
          <v-icon icon="mdi-chevron-right" size="20" class="bookmarks__arrow" />
        </button>
      </div>

      <div v-else class="bookmarks__empty">
        <v-icon icon="mdi-bookmark-outline" size="56" color="#bdbdbd" />
        <p>ブックマークしたマニュアルはありません</p>
        <p class="bookmarks__empty-hint">マニュアル詳細ページからブックマークできます</p>
      </div>
    </div>
  </div>
</template>

<style scoped>
.bookmarks__title {
  margin: 0 0 8px;
  font-size: 20px;
  font-weight: 700;
  color: var(--tmb-text);
}

.bookmarks__count {
  margin: 0 0 20px;
  font-size: 13px;
  color: var(--tmb-text-secondary);
}

.bookmarks__loading,
.bookmarks__empty {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 12px;
  padding: 80px 0;
  color: var(--tmb-text-secondary);
}

.bookmarks__empty-hint {
  font-size: 13px;
  color: var(--tmb-text-muted);
  margin: 0;
}

.bookmarks__list {
  display: flex;
  flex-direction: column;
  border: 1px solid var(--tmb-border-light);
  border-radius: var(--tmb-radius-md);
  overflow: hidden;
}

.bookmarks__item {
  display: flex;
  align-items: center;
  gap: 16px;
  width: 100%;
  padding: 16px 20px;
  border: none;
  border-bottom: 1px solid var(--tmb-border-light);
  background: var(--tmb-surface);
  cursor: pointer;
  text-align: left;
  transition: background var(--tmb-duration) var(--tmb-ease);
}

.bookmarks__item:last-child {
  border-bottom: none;
}

.bookmarks__item:hover {
  background: var(--tmb-table-header-bg);
}

.bookmarks__thumb {
  width: 80px;
  height: 60px;
  border-radius: var(--tmb-radius-sm);
  overflow: hidden;
  background: var(--tmb-border-light);
  flex-shrink: 0;
  display: flex;
  align-items: center;
  justify-content: center;
  border: 1px solid var(--tmb-border);
}

.bookmarks__thumb img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}

.bookmarks__info {
  flex: 1;
  min-width: 0;
}

.bookmarks__name {
  font-size: 15px;
  font-weight: 600;
  color: var(--tmb-text);
  margin-bottom: 4px;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.bookmarks__meta {
  display: flex;
  align-items: center;
  gap: 4px;
  font-size: 13px;
  color: var(--tmb-text-muted);
}

.bookmarks__sep {
  margin: 0 4px;
}

.bookmarks__arrow {
  color: var(--tmb-text-muted);
  flex-shrink: 0;
}
</style>
