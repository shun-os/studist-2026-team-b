<script setup lang="ts">
import { ref, onMounted, onUnmounted } from 'vue'
import { useRouter } from 'vue-router'
import AiAtomIcon from '@/components/AiAtomIcon.vue'

const router = useRouter()
const open = ref(false)
const rootRef = ref<HTMLElement | null>(null)

interface CreateItem {
  key: string
  label: string
  description?: string
  icon: string
  isAi?: boolean
  badge?: string
  action: () => void
}

const items: CreateItem[] = [
  {
    key: 'new',
    label: '新規マニュアル作成',
    icon: 'mdi-file-document-outline',
    action: () => router.push('/manuals/new'),
  },
  {
    key: 'pdf',
    label: 'PDFからマニュアル作成',
    icon: 'mdi-file-pdf-box',
    action: () => router.push('/manuals/new?source=pdf'),
  },
  {
    key: 'studio',
    label: 'スタジオで作成',
    icon: 'mdi-video-outline',
    badge: 'NEW',
    action: () => router.push('/manuals/new?source=studio'),
  },
  {
    key: 'ai',
    label: 'AI',
    description: 'チャットでマニュアルを生成',
    icon: 'ai',
    isAi: true,
    action: () => router.push('/manuals/ai-search'),
  },
]

const toggle = () => {
  open.value = !open.value
}

const selectItem = (item: CreateItem) => {
  open.value = false
  item.action()
}

const onClickOutside = (event: MouseEvent) => {
  if (rootRef.value && !rootRef.value.contains(event.target as Node)) {
    open.value = false
  }
}

onMounted(() => document.addEventListener('click', onClickOutside))
onUnmounted(() => document.removeEventListener('click', onClickOutside))
</script>

<template>
  <div ref="rootRef" class="create-menu">
    <button
      type="button"
      class="tmb-btn tmb-btn--primary create-menu__trigger"
      :class="{ open }"
      @click.stop="toggle"
    >
      <v-icon icon="mdi-plus" size="18" />
      作成
      <v-icon
        icon="mdi-chevron-down"
        size="16"
        class="create-menu__chevron"
        :class="{ open }"
      />
    </button>

    <Transition name="create-menu-drop">
      <div v-if="open" class="create-menu__panel" @click.stop>
        <button
          v-for="item in items"
          :key="item.key"
          type="button"
          class="create-menu__item"
          @click="selectItem(item)"
        >
          <span class="create-menu__item-icon" :class="{ 'is-ai': item.isAi }">
            <AiAtomIcon v-if="item.isAi" :size="22" />
            <v-icon v-else :icon="item.icon" size="22" />
          </span>
          <span class="create-menu__item-text">
            <span class="create-menu__item-label">
              {{ item.label }}
              <span v-if="item.badge" class="create-menu__badge">{{ item.badge }}</span>
            </span>
            <span v-if="item.description" class="create-menu__item-desc">{{ item.description }}</span>
          </span>
        </button>
      </div>
    </Transition>
  </div>
</template>

<style scoped>
.create-menu {
  position: relative;
  flex-shrink: 0;
}

.create-menu__trigger {
  height: var(--tmb-control-height-lg);
  padding: 0 16px 0 18px;
  font-size: 14px;
}

.create-menu__chevron {
  transition: transform var(--tmb-duration) var(--tmb-ease);
}

.create-menu__chevron.open {
  transform: rotate(180deg);
}

.create-menu__panel {
  position: absolute;
  top: calc(100% + 6px);
  right: 0;
  z-index: 50;
  min-width: 280px;
  padding: 8px 0;
  background: var(--tmb-surface);
  border: 1px solid var(--tmb-border);
  border-radius: var(--tmb-radius-md);
  box-shadow: var(--tmb-shadow-lg);
}

.create-menu-drop-enter-active,
.create-menu-drop-leave-active {
  transition:
    opacity 0.18s var(--tmb-ease),
    transform 0.18s var(--tmb-ease);
  transform-origin: top right;
}

.create-menu-drop-enter-from,
.create-menu-drop-leave-to {
  opacity: 0;
  transform: translateY(-6px) scale(0.98);
}

.create-menu__item {
  display: flex;
  align-items: center;
  gap: 14px;
  width: 100%;
  padding: 12px 18px;
  border: none;
  background: transparent;
  cursor: pointer;
  text-align: left;
  transition: background var(--tmb-duration) var(--tmb-ease);
}

.create-menu__item:hover {
  background: var(--tmb-table-header-bg);
}

.create-menu__item-icon {
  width: 28px;
  height: 28px;
  flex-shrink: 0;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  color: var(--tmb-text-secondary);
}

.create-menu__item-icon.is-ai {
  color: #6366f1;
}

.create-menu__item-text {
  display: flex;
  flex-direction: column;
  gap: 2px;
  min-width: 0;
}

.create-menu__item-label {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  font-size: 14px;
  font-weight: 500;
  color: var(--tmb-text);
  line-height: 1.3;
}

.create-menu__item-desc {
  font-size: 12px;
  color: var(--tmb-text-muted);
  line-height: 1.3;
}

.create-menu__badge {
  display: inline-flex;
  align-items: center;
  height: 18px;
  padding: 0 6px;
  border-radius: 3px;
  background: #e53935;
  color: #fff;
  font-size: 10px;
  font-weight: 700;
  letter-spacing: 0.02em;
}
</style>
