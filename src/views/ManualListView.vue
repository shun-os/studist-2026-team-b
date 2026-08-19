<script setup lang="ts">
import { ref, computed, onMounted } from 'vue'
import { useRouter, useRoute } from 'vue-router'
import CreateManualMenu from '@/components/CreateManualMenu.vue'
import { getManuals, type ManualSummary } from '@/api/manuals'

const router = useRouter()
const route = useRoute()
const manuals = ref<ManualSummary[]>([])
const loading = ref(false)
const searchQuery = ref('')
const activeTab = ref('published')
const selectedIds = ref<number[]>([])

const tabs = [
  { key: 'published', label: '公開中' },
  { key: 'draft', label: '下書き' },
  { key: 'owned', label: '所有' },
  { key: 'all', label: 'すべて' },
  { key: 'archive', label: 'アーカイブ', hasInfo: true },
]

onMounted(async () => {
  if (route.query.q) {
    searchQuery.value = String(route.query.q)
  }

  loading.value = true
  try {
    manuals.value = await getManuals()
  } catch (error) {
    console.error('Failed to load manuals:', error)
  } finally {
    loading.value = false
  }
})

const filteredManuals = computed(() => {
  let filtered = manuals.value

  if (searchQuery.value) {
    const query = searchQuery.value.toLowerCase()
    filtered = filtered.filter(
      (manual) =>
        manual.title.toLowerCase().includes(query) ||
        manual.description.toLowerCase().includes(query) ||
        manual.tags.some((tag) => tag.name.toLowerCase().includes(query)),
    )
  }

  return [...filtered].sort(
    (a, b) => new Date(b.updated_at).getTime() - new Date(a.updated_at).getTime(),
  )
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

const folderName = (manual: ManualSummary): string => {
  return manual.tags[0]?.name ?? '未分類'
}

const viewCount = (manual: ManualSummary): number => {
  return manual.step_count * 8 + manual.id
}

const toggleSelectAll = (event: Event) => {
  const checked = (event.target as HTMLInputElement).checked
  selectedIds.value = checked ? filteredManuals.value.map((m) => m.id) : []
}

const toggleSelect = (id: number) => {
  const index = selectedIds.value.indexOf(id)
  if (index === -1) {
    selectedIds.value.push(id)
  } else {
    selectedIds.value.splice(index, 1)
  }
}

const isAllSelected = computed(
  () =>
    filteredManuals.value.length > 0 &&
    selectedIds.value.length === filteredManuals.value.length,
)

const navigateToManual = (id: number) => {
  router.push(`/manuals/${id}`)
}

const navigateToEdit = (id: number) => {
  router.push(`/manuals/${id}/edit`)
}

const createManual = () => {
  router.push('/manuals/new')
}
</script>

<template>
  <div class="tmb-page manual-list">
    <div class="tmb-page__inner">
    <!-- パンくず -->
    <nav class="tmb-page__breadcrumb" aria-label="パンくず">
      <span>マニュアル</span>
      <v-icon icon="mdi-chevron-right" size="14" />
      <span class="tmb-page__breadcrumb-current">すべて</span>
    </nav>

    <!-- 検索・作成 -->
    <div class="manual-list__toolbar">
      <div class="manual-list__search-area">
        <div class="manual-list__search-wrap">
          <v-icon icon="mdi-magnify" size="20" class="manual-list__search-icon" />
          <input
            v-model="searchQuery"
            type="text"
            class="manual-list__search"
            placeholder="検索ワードを入力"
          />
        </div>
        <button class="tmb-btn tmb-btn--outline manual-list__detail-search" type="button">
          詳細検索
          <v-icon icon="mdi-chevron-down" size="14" />
        </button>
      </div>
      <CreateManualMenu />
    </div>

    <!-- タブ -->
    <div class="manual-list__tabs" role="tablist">
      <button
        v-for="tab in tabs"
        :key="tab.key"
        type="button"
        role="tab"
        class="manual-list__tab"
        :class="{ active: activeTab === tab.key }"
        :aria-selected="activeTab === tab.key"
        @click="activeTab = tab.key"
      >
        {{ tab.label }}
        <v-icon
          v-if="tab.hasInfo"
          icon="mdi-information-outline"
          size="15"
          class="manual-list__tab-info"
        />
      </button>
    </div>

    <!-- 件数・ページネーション -->
    <div class="manual-list__meta">
      <span class="manual-list__count">マニュアル：{{ filteredManuals.length }}</span>
      <div class="manual-list__pagination">
        <span class="manual-list__pagination-text">
          1 - {{ filteredManuals.length }} / {{ filteredManuals.length }}件
        </span>
        <button type="button" class="manual-list__pagination-btn" disabled aria-label="前へ">
          <v-icon icon="mdi-chevron-left" size="16" />
        </button>
        <button type="button" class="manual-list__pagination-btn" disabled aria-label="次へ">
          <v-icon icon="mdi-chevron-right" size="16" />
        </button>
      </div>
    </div>

    <!-- ローディング -->
    <div v-if="loading" class="manual-list__loading">
      <v-progress-circular indeterminate color="primary" size="32" />
    </div>

    <!-- テーブル -->
    <div v-else-if="filteredManuals.length > 0" class="manual-list__table-wrap">
      <table class="manual-list__table">
        <thead>
          <tr>
            <th class="col-check">
              <input
                type="checkbox"
                class="tmb-checkbox"
                :checked="isAllSelected"
                @change="toggleSelectAll"
              />
            </th>
            <th class="col-name">
              <span class="manual-list__th-label">
                名前
                <v-icon icon="mdi-unfold-more-horizontal" size="15" />
              </span>
            </th>
            <th class="col-views">
              <span class="manual-list__th-label">
                閲覧数
                <v-icon icon="mdi-unfold-more-horizontal" size="15" />
              </span>
            </th>
            <th class="col-owner">
              <span class="manual-list__th-label">
                所有者
                <v-icon icon="mdi-unfold-more-horizontal" size="15" />
              </span>
            </th>
            <th class="col-folder">
              <span class="manual-list__th-label">
                フォルダ
                <v-icon icon="mdi-unfold-more-horizontal" size="15" />
              </span>
            </th>
            <th class="col-date">
              <span class="manual-list__th-label">
                最終更新日
                <v-icon icon="mdi-unfold-more-horizontal" size="15" />
              </span>
            </th>
            <th class="col-action">
              <v-icon icon="mdi-cog-outline" size="18" color="#9e9e9e" />
            </th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="manual in filteredManuals" :key="manual.id">
            <td class="col-check">
              <input
                type="checkbox"
                class="tmb-checkbox"
                :checked="selectedIds.includes(manual.id)"
                @change="toggleSelect(manual.id)"
              />
            </td>
            <td class="col-name">
              <div class="manual-list__name-cell" @click="navigateToManual(manual.id)">
                <div class="manual-list__thumb">
                  <img
                    v-if="manual.thumbnail_url"
                    :src="manual.thumbnail_url"
                    :alt="manual.title"
                  />
                  <v-icon v-else icon="mdi-image-outline" size="28" color="#bdbdbd" />
                </div>
                <div class="manual-list__name-text">
                  <div class="manual-list__title">{{ manual.title }}</div>
                  <div class="manual-list__desc">{{ manual.description }}</div>
                </div>
              </div>
            </td>
            <td class="col-views">
              <span class="manual-list__views">{{ viewCount(manual) }}</span>
            </td>
            <td class="col-owner">
              <span class="manual-list__owner">グループ管理者</span>
            </td>
            <td class="col-folder">
              <span class="manual-list__folder">
                <v-icon icon="mdi-folder-outline" size="17" />
                {{ folderName(manual) }}
              </span>
            </td>
            <td class="col-date">
              <span class="manual-list__date">{{ formatDateTime(manual.updated_at) }}</span>
            </td>
            <td class="col-action">
              <button
                type="button"
                class="manual-list__edit"
                @click="navigateToEdit(manual.id)"
              >
                <v-icon icon="mdi-pencil-outline" size="18" />
                <span>編集</span>
              </button>
            </td>
          </tr>
        </tbody>
      </table>
    </div>

    <!-- 空状態 -->
    <div v-else class="manual-list__empty">
      <v-icon icon="mdi-file-document-outline" size="56" color="#bdbdbd" />
      <p>マニュアルがありません</p>
      <button class="tmb-btn tmb-btn--primary" type="button" @click="createManual">
        <v-icon icon="mdi-plus" size="16" />
        作成
      </button>
    </div>
    </div>
  </div>
</template>

<style scoped>
.manual-list .tmb-page__inner {
  padding: 16px 24px 48px;
}

/* Toolbar */
.manual-list__toolbar {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 20px;
  margin-bottom: 18px;
}

.manual-list__search-area {
  display: flex;
  align-items: center;
  gap: 12px;
  flex: 1;
}

.manual-list__search-wrap {
  position: relative;
  flex: 1;
  max-width: 520px;
}

.manual-list__search-icon {
  position: absolute;
  left: 16px;
  top: 50%;
  transform: translateY(-50%);
  color: var(--tmb-text-muted);
  pointer-events: none;
}

.manual-list__search {
  width: 100%;
  height: var(--tmb-control-height-lg);
  padding: 0 18px 0 44px;
  border: 1px solid var(--tmb-border);
  border-radius: var(--tmb-radius-pill);
  font-size: 14px;
  color: var(--tmb-text);
  background: var(--tmb-surface);
  outline: none;
  box-shadow: var(--tmb-shadow-sm);
  transition: border-color var(--tmb-duration) var(--tmb-ease), box-shadow var(--tmb-duration) var(--tmb-ease);
}

.manual-list__search::placeholder {
  color: var(--tmb-text-muted);
}

.manual-list__search:focus {
  border-color: var(--tmb-blue);
  box-shadow: 0 0 0 3px var(--tmb-blue-soft);
}

.manual-list__detail-search {
  flex-shrink: 0;
  height: var(--tmb-control-height-lg);
  font-size: 14px;
}

.manual-list__create {
  flex-shrink: 0;
  height: var(--tmb-control-height-lg);
  padding: 0 20px;
  font-size: 14px;
}

/* Tabs */
.manual-list__tabs {
  display: flex;
  border-bottom: 1px solid var(--tmb-border);
  margin-bottom: 0;
}

.manual-list__tab {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  height: 46px;
  padding: 0 20px;
  border: none;
  background: transparent;
  font-size: 14px;
  color: var(--tmb-text-secondary);
  cursor: pointer;
  border-bottom: 3px solid transparent;
  margin-bottom: -1px;
  transition: color var(--tmb-duration) var(--tmb-ease);
}

.manual-list__tab:hover {
  color: var(--tmb-text);
}

.manual-list__tab.active {
  color: var(--tmb-blue);
  border-bottom-color: var(--tmb-blue);
  font-weight: 600;
}

.manual-list__tab-info {
  color: var(--tmb-text-muted);
}

/* Meta */
.manual-list__meta {
  display: flex;
  align-items: center;
  justify-content: space-between;
  min-height: 44px;
  padding: 8px 0;
}

.manual-list__count {
  font-size: 13px;
  color: var(--tmb-text-secondary);
}

.manual-list__pagination {
  display: flex;
  align-items: center;
  gap: 6px;
}

.manual-list__pagination-text {
  font-size: 13px;
  color: var(--tmb-text-secondary);
  margin-right: 4px;
}

.manual-list__pagination-btn {
  display: flex;
  align-items: center;
  justify-content: center;
  width: 32px;
  height: 32px;
  border: none;
  background: transparent;
  cursor: pointer;
  color: var(--tmb-text-secondary);
  border-radius: var(--tmb-radius-sm);
}

.manual-list__pagination-btn:hover:not(:disabled) {
  background: var(--tmb-border-light);
}

.manual-list__pagination-btn:disabled {
  opacity: 0.35;
  cursor: default;
}

/* Loading */
.manual-list__loading {
  display: flex;
  justify-content: center;
  padding: 80px 0;
}

/* Table */
.manual-list__table-wrap {
  overflow-x: auto;
}

.manual-list__table {
  width: 100%;
  border-collapse: collapse;
  table-layout: fixed;
}

.manual-list__table thead tr {
  background: var(--tmb-table-header-bg);
}

.manual-list__table th {
  height: 44px;
  padding: 0 16px;
  text-align: left;
  font-weight: 600;
  font-size: 13px;
  color: var(--tmb-text-secondary);
  border-bottom: 1px solid var(--tmb-border);
  white-space: nowrap;
}

.manual-list__th-label {
  display: inline-flex;
  align-items: center;
  gap: 4px;
}

.manual-list__th-label .v-icon {
  opacity: 0.45;
}

.manual-list__table tbody tr {
  height: var(--tmb-row-height);
  border-bottom: 1px solid var(--tmb-border-light);
  transition: background var(--tmb-duration) var(--tmb-ease);
}

.manual-list__table tbody tr:hover {
  background: #f8fafc;
}

.manual-list__table td {
  padding: 12px 16px;
  vertical-align: middle;
  overflow: hidden;
}

/* Column widths */
.col-check {
  width: 52px;
  text-align: center;
}

.col-check .tmb-checkbox {
  display: block;
  margin: 0 auto;
}

.col-name {
  width: 38%;
  min-width: 280px;
}

.col-views {
  width: 9%;
  text-align: right;
}

.col-owner {
  width: 13%;
}

.col-folder {
  width: 16%;
}

.col-date {
  width: 16%;
}

.col-action {
  width: 64px;
  text-align: center;
}

/* Name cell */
.manual-list__name-cell {
  display: flex;
  align-items: center;
  gap: 16px;
  cursor: pointer;
  min-width: 0;
}

.manual-list__thumb {
  width: var(--tmb-thumb-w);
  height: var(--tmb-thumb-h);
  border-radius: var(--tmb-radius-sm);
  overflow: hidden;
  background: var(--tmb-border-light);
  flex-shrink: 0;
  display: flex;
  align-items: center;
  justify-content: center;
  border: 1px solid var(--tmb-border);
}

.manual-list__thumb img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}

.manual-list__name-text {
  min-width: 0;
  flex: 1;
}

.manual-list__title {
  font-weight: 600;
  font-size: 15px;
  color: var(--tmb-text);
  line-height: 1.45;
  margin-bottom: 4px;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.manual-list__desc {
  font-size: 13px;
  color: var(--tmb-text-muted);
  line-height: 1.45;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

/* Cell text */
.manual-list__views {
  font-size: 14px;
  color: var(--tmb-text);
}

.manual-list__owner {
  font-size: 13px;
  color: var(--tmb-text-secondary);
}

.manual-list__folder {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  font-size: 13px;
  color: var(--tmb-blue-link);
  cursor: pointer;
}

.manual-list__folder:hover {
  text-decoration: underline;
}

.manual-list__date {
  font-size: 13px;
  color: var(--tmb-text-secondary);
  white-space: nowrap;
}

/* Edit button */
.manual-list__edit {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 3px;
  width: 52px;
  height: 56px;
  border: none;
  background: transparent;
  cursor: pointer;
  color: var(--tmb-blue);
  padding: 0;
  margin: 0 auto;
  border-radius: var(--tmb-radius-sm);
  transition: background var(--tmb-duration) var(--tmb-ease);
}

.manual-list__edit span {
  font-size: 11px;
  line-height: 1;
  font-weight: 500;
}

.manual-list__edit:hover {
  background: var(--tmb-blue-soft);
}

/* Empty */
.manual-list__empty {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 16px;
  padding: 80px 0;
  color: var(--tmb-text-secondary);
  font-size: 15px;
}
</style>
