<script setup lang="ts">
import { ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import AiAtomIcon from '@/components/AiAtomIcon.vue'

const route = useRoute()
const router = useRouter()
const collapsed = ref(false)

interface SubItem {
  title: string
  route?: string
  isAi?: boolean
}

interface MenuSection {
  key: string
  title: string
  icon: string
  children: SubItem[]
}

const expandedSections = ref<Record<string, boolean>>({
  manual: true,
  portal: false,
  training: false,
  workflow: false,
  task: false,
  report: false,
})

const menuSections: MenuSection[] = [
  {
    key: 'manual',
    title: 'マニュアル',
    icon: 'mdi-book-open-page-variant-outline',
    children: [
      { title: 'AIで調べる', route: '/manuals/ai-search', isAi: true },
      { title: '画像で調べる', route: '/manuals/image-search', isAi: true },
      { title: '画像を自動編集', route: '/manuals/image-editing', isAi: true },
      { title: 'すべて', route: '/manuals' },
      { title: 'フォルダ別', route: '/manuals/folders' },
      { title: '新着マニュアル', route: '/manuals/new-arrivals' },
      { title: '最近見たマニュアル', route: '/manuals/recent' },
      { title: 'ブックマーク', route: '/manuals/bookmarks' },
      { title: 'バックアップ', route: '/manuals/backup' },
    ],
  },
  {
    key: 'portal',
    title: 'ポータルページ',
    icon: 'mdi-view-dashboard-outline',
    children: [{ title: '一覧', route: '/portal' }],
  },
  {
    key: 'training',
    title: 'トレーニング',
    icon: 'mdi-school-outline',
    children: [{ title: 'マイコース', route: '/training' }],
  },
  {
    key: 'workflow',
    title: '承認ワークフロー',
    icon: 'mdi-check-decagram-outline',
    children: [
      { title: '申請', route: '/workflow/request' },
      { title: '承認', route: '/workflow/approve' },
    ],
  },
  {
    key: 'task',
    title: 'タスク',
    icon: 'mdi-clipboard-check-outline',
    children: [],
  },
  {
    key: 'report',
    title: 'レポート',
    icon: 'mdi-chart-bar',
    children: [{ title: '一覧', route: '/reports' }],
  },
]

const toggleSection = (key: string) => {
  if (collapsed.value) {
    collapsed.value = false
    expandedSections.value[key] = true
    return
  }
  expandedSections.value[key] = !expandedSections.value[key]
}

const isSubActive = (sub: SubItem): boolean => {
  if (!sub.route) return false
  if (sub.route === '/manuals') return route.path === '/manuals'
  return route.path === sub.route
}

const isSectionActive = (section: MenuSection): boolean =>
  section.children.some((sub) => isSubActive(sub))

const navigate = (sub: SubItem) => {
  if (sub.route) router.push(sub.route)
}

const toggleCollapse = () => {
  collapsed.value = !collapsed.value
}
</script>

<template>
  <aside class="tmb-sidebar" :class="{ collapsed }">
    <nav class="tmb-sidebar__nav">
      <div v-for="section in menuSections" :key="section.key" class="tmb-sidebar__section">
        <button
          type="button"
          class="tmb-sidebar__section-header"
          :class="{ active: isSectionActive(section), expanded: expandedSections[section.key] }"
          @click="toggleSection(section.key)"
        >
          <v-icon :icon="section.icon" size="20" class="tmb-sidebar__icon" />
          <span v-if="!collapsed" class="tmb-sidebar__label">{{ section.title }}</span>
          <v-icon
            v-if="!collapsed && section.children.length > 0"
            :icon="expandedSections[section.key] ? 'mdi-chevron-down' : 'mdi-chevron-right'"
            size="16"
            class="tmb-sidebar__chevron"
            :class="{ expanded: expandedSections[section.key] }"
          />
        </button>

        <div
          v-if="!collapsed && section.children.length > 0"
          class="tmb-sidebar__submenu-wrap"
          :class="{ expanded: expandedSections[section.key] }"
        >
          <div class="tmb-sidebar__submenu-inner">
            <div class="tmb-sidebar__submenu">
              <button
                v-for="sub in section.children"
                :key="sub.title"
                type="button"
                class="tmb-sidebar__subitem"
                :class="{ active: isSubActive(sub), 'is-ai': sub.isAi }"
                @click="navigate(sub)"
              >
                <span class="tmb-sidebar__subitem-icon">
                  <AiAtomIcon v-if="sub.isAi" :size="16" />
                </span>
                <span class="tmb-sidebar__subitem-label">{{ sub.title }}</span>
              </button>
            </div>
          </div>
        </div>
      </div>
    </nav>

    <footer class="tmb-sidebar__footer">
      <button type="button" class="tmb-sidebar__collapse" @click="toggleCollapse">
        <v-icon
          :icon="collapsed ? 'mdi-chevron-double-right' : 'mdi-chevron-double-left'"
          size="16"
        />
        <span v-if="!collapsed">折りたたむ</span>
      </button>
    </footer>
  </aside>
</template>

<style scoped>
.tmb-sidebar {
  width: var(--tmb-sidebar-width);
  height: 100%;
  flex-shrink: 0;
  background: var(--tmb-navy);
  color: #fff;
  display: flex;
  flex-direction: column;
  transition: width 0.22s var(--tmb-ease);
  overflow: hidden;
}

.tmb-sidebar.collapsed {
  width: var(--tmb-sidebar-collapsed);
}

.tmb-sidebar__nav {
  flex: 1;
  padding: 10px 8px;
  overflow-y: auto;
  overflow-x: hidden;
}

.tmb-sidebar__section {
  margin-bottom: 2px;
}

.tmb-sidebar__section-header {
  display: flex;
  align-items: center;
  gap: 10px;
  width: 100%;
  height: 42px;
  padding: 0 12px;
  border: none;
  border-radius: var(--tmb-radius-sm);
  background: transparent;
  color: rgba(255, 255, 255, 0.78);
  font-size: 14px;
  font-weight: 500;
  cursor: pointer;
  text-align: left;
  transition: background var(--tmb-duration) var(--tmb-ease), color var(--tmb-duration) var(--tmb-ease);
}

.tmb-sidebar__section-header:hover {
  background: var(--tmb-navy-hover);
  color: #fff;
}

.tmb-sidebar__section-header.active {
  color: #fff;
}

.tmb-sidebar__icon {
  flex-shrink: 0;
  opacity: 0.9;
}

.collapsed .tmb-sidebar__section-header {
  justify-content: center;
  padding: 0;
}

.tmb-sidebar__label {
  flex: 1;
  white-space: nowrap;
}

.tmb-sidebar__chevron {
  opacity: 0.55;
  flex-shrink: 0;
  transition: transform 0.22s var(--tmb-ease);
}

.tmb-sidebar__chevron.expanded {
  transform: rotate(0deg);
}

/* Accordion animation */
.tmb-sidebar__submenu-wrap {
  display: grid;
  grid-template-rows: 0fr;
  transition: grid-template-rows 0.22s var(--tmb-ease);
}

.tmb-sidebar__submenu-wrap.expanded {
  grid-template-rows: 1fr;
}

.tmb-sidebar__submenu-inner {
  overflow: hidden;
}

.tmb-sidebar__submenu {
  display: flex;
  flex-direction: column;
  gap: 2px;
  padding: 4px 0 6px 8px;
}

.tmb-sidebar__subitem {
  display: flex;
  align-items: center;
  gap: 8px;
  width: 100%;
  min-height: 36px;
  padding: 8px 12px;
  border: none;
  border-radius: var(--tmb-radius-sm);
  background: transparent;
  color: rgba(255, 255, 255, 0.62);
  font-size: 13px;
  cursor: pointer;
  text-align: left;
  transition: background var(--tmb-duration) var(--tmb-ease), color var(--tmb-duration) var(--tmb-ease);
}

.tmb-sidebar__subitem:hover {
  background: var(--tmb-navy-hover);
  color: #fff;
}

.tmb-sidebar__subitem.active {
  background: rgba(255, 255, 255, 0.12);
  color: #fff;
}

.tmb-sidebar__subitem.is-ai.active {
  background: rgba(99, 102, 241, 0.28);
}

.tmb-sidebar__subitem-icon {
  width: 16px;
  height: 16px;
  flex-shrink: 0;
  display: inline-flex;
  align-items: center;
  justify-content: center;
}

.tmb-sidebar__subitem-label {
  flex: 1;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
  line-height: 1.3;
}

.tmb-sidebar__footer {
  flex-shrink: 0;
  border-top: 1px solid rgba(255, 255, 255, 0.1);
  background: rgba(0, 0, 0, 0.12);
  padding: 0 8px;
}

.tmb-sidebar__collapse {
  display: flex;
  align-items: center;
  gap: 8px;
  width: 100%;
  height: 48px;
  padding: 0 12px;
  border: none;
  background: transparent;
  color: rgba(255, 255, 255, 0.55);
  font-size: 13px;
  cursor: pointer;
  transition: color var(--tmb-duration) var(--tmb-ease), background var(--tmb-duration) var(--tmb-ease);
}

.tmb-sidebar__collapse:hover {
  color: rgba(255, 255, 255, 0.9);
  background: var(--tmb-navy-hover);
}

.collapsed .tmb-sidebar__collapse {
  justify-content: center;
  padding: 0;
}
</style>
