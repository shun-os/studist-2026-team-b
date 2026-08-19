<script setup lang="ts">
import { onMounted, ref, computed, nextTick } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { getManual, type Manual } from '@/api/manuals'
import {
  getEngagement,
  toggleBookmark,
  toggleGoodJob,
  createComment,
  deleteComment,
  type Comment,
  type Engagement,
} from '@/api/engagement'

const route = useRoute()
const router = useRouter()

const manual = ref<Manual | null>(null)
const engagement = ref<Engagement | null>(null)
const loading = ref(true)
const showToc = ref(false)
const commentText = ref('')
const commentStepId = ref<number | null>(null)
const submitting = ref(false)
const actionMessage = ref('')
const commentSectionRef = ref<HTMLElement | null>(null)

onMounted(async () => {
  loading.value = true
  try {
    const id = route.params.id as string
    const [manualData, engagementData] = await Promise.all([getManual(id), getEngagement(id)])
    manual.value = manualData
    engagement.value = engagementData
  } catch (error) {
    console.error('Failed to load manual:', error)
  } finally {
    loading.value = false
  }
})

const folderName = computed(() => manual.value?.tags[0]?.name ?? '未分類')

const formatDateTime = (dateStr?: string): string => {
  if (!dateStr) return ''
  const date = new Date(dateStr)
  const y = date.getFullYear()
  const m = String(date.getMonth() + 1).padStart(2, '0')
  const d = String(date.getDate()).padStart(2, '0')
  const h = String(date.getHours()).padStart(2, '0')
  const min = String(date.getMinutes()).padStart(2, '0')
  return `${y}/${m}/${d} ${h}:${min}`
}

const sortedSteps = computed(() => {
  if (!manual.value) return []
  return [...manual.value.steps].sort((a, b) => (a.position ?? 0) - (b.position ?? 0))
})

const comments = computed(() => engagement.value?.comments ?? [])
const bookmarked = computed(() => engagement.value?.bookmarked ?? false)
const goodJobCount = computed(() => engagement.value?.good_job_count ?? 0)
const goodJobByMe = computed(() => engagement.value?.good_job_by_me ?? false)

const commentPlaceholder = computed(() => {
  if (commentStepId.value) {
    const step = sortedSteps.value.find((s) => s.id === commentStepId.value)
    return step ? `STEP「${step.title}」へのコメント（200文字以内）` : 'コメントを入力（200文字以内）'
  }
  return 'コメントを入力（200文字以内）'
})

const showToast = (message: string) => {
  actionMessage.value = message
  setTimeout(() => {
    actionMessage.value = ''
  }, 2000)
}

const goBack = () => router.push('/manuals')

const editManual = () => router.push(`/manuals/${manual.value?.id}/edit`)

const copyTitleAndUrl = async () => {
  if (!manual.value) return
  const text = `${manual.value.title}\n${window.location.href}`
  await navigator.clipboard.writeText(text)
  showToast('タイトルとURLをコピーしました')
}

const scrollToStep = (index: number) => {
  const el = document.getElementById(`step-${index}`)
  el?.scrollIntoView({ behavior: 'smooth', block: 'start' })
  showToc.value = false
}

const scrollToComments = (stepId?: number) => {
  commentStepId.value = stepId ?? null
  nextTick(() => {
    commentSectionRef.value?.scrollIntoView({ behavior: 'smooth', block: 'start' })
  })
}

const handleToggleBookmark = async () => {
  if (!manual.value || !engagement.value) return
  try {
    const result = await toggleBookmark(manual.value.id)
    engagement.value.bookmarked = result.bookmarked
    showToast(result.bookmarked ? 'ブックマークに追加しました' : 'ブックマークを解除しました')
  } catch {
    showToast('ブックマークの更新に失敗しました')
  }
}

const handleToggleGoodJob = async () => {
  if (!manual.value || !engagement.value) return
  try {
    const result = await toggleGoodJob(manual.value.id)
    engagement.value.good_job_by_me = result.good_job_by_me
    engagement.value.good_job_count = result.good_job_count
  } catch {
    showToast('グッジョブの更新に失敗しました')
  }
}

const submitComment = async () => {
  if (!manual.value || !engagement.value || !commentText.value.trim()) return
  submitting.value = true
  try {
    const comment = await createComment(manual.value.id, commentText.value.trim(), commentStepId.value)
    engagement.value.comments.unshift(comment)
    engagement.value.comment_count = engagement.value.comments.length
    commentText.value = ''
    commentStepId.value = null
    showToast('コメントを投稿しました')
  } catch (error) {
    showToast(error instanceof Error ? error.message : 'コメントの投稿に失敗しました')
  } finally {
    submitting.value = false
  }
}

const removeComment = async (comment: Comment) => {
  if (!manual.value || !engagement.value) return
  try {
    await deleteComment(manual.value.id, comment.id)
    engagement.value.comments = engagement.value.comments.filter((c) => c.id !== comment.id)
    engagement.value.comment_count = engagement.value.comments.length
    showToast('コメントを削除しました')
  } catch {
    showToast('コメントの削除に失敗しました')
  }
}

const clearComment = () => {
  commentText.value = ''
  commentStepId.value = null
}

const stepCommentCount = (stepId?: number): number => {
  if (!stepId) return 0
  return comments.value.filter((c) => c.step_id === stepId).length
}
</script>

<template>
  <div class="manual-reader">
    <!-- ローディング -->
    <div v-if="loading" class="manual-reader__loading">
      <v-progress-circular indeterminate color="primary" size="32" />
    </div>

    <template v-else-if="manual">
      <!-- トップバー -->
      <header class="manual-reader__topbar">
        <div class="manual-reader__topbar-left">
          <button type="button" class="manual-reader__icon-btn" aria-label="戻る" @click="goBack">
            <v-icon icon="mdi-arrow-left" size="20" />
          </button>
          <button type="button" class="manual-reader__icon-btn" aria-label="メニュー">
            <v-icon icon="mdi-dots-horizontal" size="20" />
          </button>
          <nav class="manual-reader__breadcrumb" aria-label="パンくず">
            <v-icon icon="mdi-chevron-right" size="14" color="#9e9e9e" />
            <span>{{ folderName }}</span>
          </nav>
        </div>
        <div class="manual-reader__topbar-right">
          <button type="button" class="manual-reader__text-btn">
            <v-icon icon="mdi-web" size="16" />
            Language
            <v-icon icon="mdi-chevron-down" size="14" />
          </button>
          <button type="button" class="manual-reader__icon-btn" aria-label="レポート">
            <v-icon icon="mdi-chart-line" size="18" />
          </button>
          <button type="button" class="manual-reader__outline-btn">
            <v-icon icon="mdi-play-box-outline" size="16" />
            スライドショー
          </button>
          <button type="button" class="manual-reader__outline-btn">
            <v-icon icon="mdi-qrcode" size="16" />
            QRコード出力
          </button>
          <button type="button" class="manual-reader__icon-btn" aria-label="その他">
            <v-icon icon="mdi-dots-vertical" size="18" />
          </button>
        </div>
      </header>

      <!-- アクションバー -->
      <div class="manual-reader__actions">
        <button
          type="button"
          class="manual-reader__action"
          :class="{ active: bookmarked }"
          @click="handleToggleBookmark"
        >
          <v-icon :icon="bookmarked ? 'mdi-bookmark' : 'mdi-bookmark-outline'" size="20" />
          <span>ブックマーク</span>
        </button>
        <button
          type="button"
          class="manual-reader__action"
          :class="{ active: goodJobByMe }"
          @click="handleToggleGoodJob"
        >
          <v-icon :icon="goodJobByMe ? 'mdi-thumb-up' : 'mdi-thumb-up-outline'" size="20" />
          <span>グッジョブ{{ goodJobCount > 0 ? ` ${goodJobCount}` : '' }}</span>
        </button>
        <button type="button" class="manual-reader__action" @click="scrollToComments()">
          <v-icon icon="mdi-comment-outline" size="20" />
          <span>コメント{{ comments.length > 0 ? ` ${comments.length}` : '' }}</span>
        </button>
        <button type="button" class="manual-reader__action" @click="editManual">
          <v-icon icon="mdi-pencil-outline" size="20" />
          <span>編集</span>
        </button>
        <button type="button" class="manual-reader__action">
          <v-icon icon="mdi-content-copy" size="20" />
          <span>複製</span>
        </button>
      </div>

      <!-- タイトルセクション -->
      <section class="manual-reader__header">
        <h1 class="manual-reader__title">{{ manual.title }}</h1>
        <div class="manual-reader__meta-row">
          <div class="manual-reader__meta">
            <span class="manual-reader__meta-label">最終更新</span>
            <div class="manual-reader__avatar">
              <v-icon icon="mdi-account" size="16" color="#9e9e9e" />
            </div>
            <span class="manual-reader__meta-user">グループ管理者</span>
            <span class="manual-reader__meta-date">{{ formatDateTime(manual.updated_at) }}</span>
          </div>
          <button type="button" class="manual-reader__copy-link" @click="copyTitleAndUrl">
            <v-icon icon="mdi-link-variant" size="14" />
            タイトルとURLをコピー
          </button>
        </div>
      </section>

      <!-- イントロ -->
      <section class="manual-reader__intro">
        <div class="manual-reader__intro-image">
          <img
            v-if="manual.thumbnail_url"
            :src="manual.thumbnail_url"
            :alt="manual.title"
          />
          <div v-else class="manual-reader__intro-placeholder">
            <v-icon icon="mdi-image-outline" size="48" color="#ccc" />
          </div>
        </div>
        <div class="manual-reader__intro-text">
          <p>{{ manual.description }}</p>
          <div v-if="manual.tags.length > 0" class="manual-reader__links">
            <h3>リンク</h3>
            <a href="#" class="manual-reader__link-item" @click.prevent>
              <v-icon icon="mdi-link-variant" size="14" />
              {{ manual.title }}
            </a>
          </div>
        </div>
      </section>

      <!-- ステップエリア -->
      <section class="manual-reader__steps-area">
        <!-- 目次ボタン -->
        <button
          type="button"
          class="manual-reader__toc-btn"
          :class="{ open: showToc }"
          @click="showToc = !showToc"
        >
          <v-icon icon="mdi-format-list-bulleted" size="16" />
          目次
        </button>

        <!-- 目次パネル -->
        <div v-if="showToc" class="manual-reader__toc-panel">
          <button
            v-for="(step, index) in sortedSteps"
            :key="step.id ?? index"
            type="button"
            class="manual-reader__toc-item"
            @click="scrollToStep(index)"
          >
            <span class="manual-reader__toc-num">STEP {{ index + 1 }}</span>
            {{ step.title }}
          </button>
        </div>

        <!-- ステップ一覧 -->
        <div class="manual-reader__steps">
          <div
            v-for="(step, index) in sortedSteps"
            :id="`step-${index}`"
            :key="step.id ?? index"
            class="manual-reader__step"
          >
            <!-- タイムライン -->
            <div class="manual-reader__timeline">
              <div class="manual-reader__step-badge">
                <span class="manual-reader__step-badge-label">STEP</span>
                <span class="manual-reader__step-badge-num">{{ index + 1 }}</span>
              </div>
            </div>

            <!-- ステップカード -->
            <div class="manual-reader__step-card">
              <h2 class="manual-reader__step-title">{{ step.title }}</h2>
              <div class="manual-reader__step-body">
                <div class="manual-reader__step-image">
                  <img
                    v-if="step.image_url"
                    :src="step.image_url"
                    :alt="step.title"
                  />
                  <div v-else class="manual-reader__step-image-placeholder">
                    <v-icon icon="mdi-image-outline" size="40" color="#ccc" />
                  </div>
                </div>
                <div class="manual-reader__step-desc">
                  <p>{{ step.description }}</p>
                </div>
              </div>
              <div class="manual-reader__step-footer">
                <button
                  type="button"
                  class="manual-reader__step-comment"
                  @click="scrollToComments(step.id)"
                >
                  <v-icon icon="mdi-comment-outline" size="16" />
                  コメント
                  <span v-if="stepCommentCount(step.id) > 0" class="manual-reader__step-comment-count">
                    {{ stepCommentCount(step.id) }}
                  </span>
                </button>
              </div>
            </div>
          </div>
        </div>

        <!-- コメント -->
        <div ref="commentSectionRef" class="manual-reader__comment-section">
          <div class="manual-reader__comment-header">
            <v-icon icon="mdi-comment-outline" size="18" />
            <span>コメント（{{ comments.length }}）</span>
          </div>

          <div v-if="comments.length > 0" class="manual-reader__comment-list">
            <article v-for="comment in comments" :key="comment.id" class="manual-reader__comment-item">
              <div class="manual-reader__comment-item-header">
                <div class="manual-reader__comment-author">
                  <span class="manual-reader__comment-avatar">
                    <v-icon icon="mdi-account" size="14" />
                  </span>
                  <span class="manual-reader__comment-name">{{ comment.author_name }}</span>
                  <span class="manual-reader__comment-date">{{ formatDateTime(comment.created_at) }}</span>
                </div>
                <button
                  v-if="comment.is_mine"
                  type="button"
                  class="manual-reader__comment-delete"
                  @click="removeComment(comment)"
                >
                  削除
                </button>
              </div>
              <p v-if="comment.step_title" class="manual-reader__comment-step">
                STEP: {{ comment.step_title }}
              </p>
              <p class="manual-reader__comment-body">{{ comment.body }}</p>
            </article>
          </div>

          <p v-else class="manual-reader__comment-empty">まだコメントはありません</p>

          <textarea
            v-model="commentText"
            class="manual-reader__comment-input"
            rows="4"
            :placeholder="commentPlaceholder"
            maxlength="200"
          />
          <div class="manual-reader__comment-actions">
            <button type="button" class="manual-reader__comment-clear" @click="clearComment">
              クリア
            </button>
            <button
              type="button"
              class="manual-reader__comment-submit"
              :disabled="!commentText.trim() || submitting"
              @click="submitComment"
            >
              {{ submitting ? '投稿中...' : '投稿' }}
            </button>
          </div>
        </div>
      </section>

      <div v-if="actionMessage" class="manual-reader__toast">{{ actionMessage }}</div>

      <!-- フッター -->
      <footer class="manual-reader__footer">
        Copyright 2013 - 2026 Studist Corporation. All Rights Reserved.
      </footer>
    </template>
  </div>
</template>

<style scoped>
.manual-reader {
  min-height: 100vh;
  background: var(--tmb-surface);
}

.manual-reader__loading {
  display: flex;
  justify-content: center;
  padding: 120px 0;
}

/* Top bar */
.manual-reader__topbar {
  display: flex;
  align-items: center;
  justify-content: space-between;
  height: var(--tmb-header-height);
  padding: 0 20px;
  border-bottom: 1px solid var(--tmb-border-light);
  background: var(--tmb-surface);
}

.manual-reader__topbar-left,
.manual-reader__topbar-right {
  display: flex;
  align-items: center;
  gap: 4px;
}

.manual-reader__breadcrumb {
  display: flex;
  align-items: center;
  gap: 4px;
  font-size: 13px;
  color: var(--tmb-text-secondary);
  margin-left: 4px;
}

.manual-reader__icon-btn {
  width: var(--tmb-icon-btn);
  height: var(--tmb-icon-btn);
  border: none;
  background: transparent;
  border-radius: var(--tmb-radius-sm);
  cursor: pointer;
  display: flex;
  align-items: center;
  justify-content: center;
  color: var(--tmb-text-secondary);
  transition: background var(--tmb-duration) var(--tmb-ease);
}

.manual-reader__icon-btn:hover {
  background: var(--tmb-border-light);
}

.manual-reader__text-btn {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  height: var(--tmb-control-height);
  padding: 0 10px;
  border: none;
  background: transparent;
  font-size: 12px;
  color: var(--tmb-text-secondary);
  cursor: pointer;
  border-radius: var(--tmb-radius-sm);
  transition: background var(--tmb-duration) var(--tmb-ease);
}

.manual-reader__text-btn:hover {
  background: var(--tmb-border-light);
}

.manual-reader__outline-btn {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  height: var(--tmb-control-height);
  padding: 0 12px;
  border: 1px solid var(--tmb-border);
  border-radius: var(--tmb-radius-sm);
  background: var(--tmb-surface);
  font-size: 12px;
  color: var(--tmb-text);
  cursor: pointer;
  white-space: nowrap;
  transition: background var(--tmb-duration) var(--tmb-ease);
}

.manual-reader__outline-btn:hover {
  background: var(--tmb-table-header-bg);
}

/* Action bar */
.manual-reader__actions {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 24px;
  padding: 10px 20px;
  border-bottom: 1px solid var(--tmb-border-light);
  background: var(--tmb-surface);
}

.manual-reader__action {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 4px;
  border: none;
  background: transparent;
  cursor: pointer;
  color: var(--tmb-text-secondary);
  padding: 6px 10px;
  border-radius: var(--tmb-radius-sm);
  min-width: 68px;
  transition: background var(--tmb-duration) var(--tmb-ease), color var(--tmb-duration) var(--tmb-ease);
}

.manual-reader__action span {
  font-size: 11px;
}

.manual-reader__action:hover {
  background: var(--tmb-border-light);
  color: var(--tmb-text);
}

.manual-reader__action.active {
  color: var(--tmb-blue);
}

.manual-reader__action.active span {
  font-weight: 600;
}

/* Header */
.manual-reader__header {
  padding: 28px 32px 24px;
  max-width: var(--tmb-content-max);
  margin: 0 auto;
}

.manual-reader__title {
  font-size: 22px;
  font-weight: 700;
  color: var(--tmb-text);
  margin: 0 0 16px;
  line-height: 1.4;
}

.manual-reader__meta-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16px;
}

.manual-reader__meta {
  display: flex;
  align-items: center;
  gap: 8px;
  font-size: 12px;
  color: var(--tmb-text-secondary);
}

.manual-reader__meta-label {
  color: var(--tmb-text-muted);
}

.manual-reader__avatar {
  width: 24px;
  height: 24px;
  border-radius: 50%;
  background: #e0e0e0;
  display: flex;
  align-items: center;
  justify-content: center;
}

.manual-reader__meta-user {
  color: var(--tmb-text);
}

.manual-reader__copy-link {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  border: none;
  background: transparent;
  font-size: 12px;
  color: var(--tmb-blue-link);
  cursor: pointer;
  white-space: nowrap;
}

.manual-reader__copy-link:hover {
  text-decoration: underline;
}

/* Intro */
.manual-reader__intro {
  display: flex;
  gap: 32px;
  padding: 0 32px 40px;
  max-width: var(--tmb-content-max);
  margin: 0 auto;
}

.manual-reader__intro-image {
  width: 320px;
  flex-shrink: 0;
}

.manual-reader__intro-image img {
  width: 100%;
  border-radius: var(--tmb-radius-md);
  display: block;
}

.manual-reader__intro-placeholder {
  width: 100%;
  height: 220px;
  background: var(--tmb-border-light);
  border-radius: var(--tmb-radius-md);
  display: flex;
  align-items: center;
  justify-content: center;
}

.manual-reader__intro-text {
  flex: 1;
  min-width: 0;
}

.manual-reader__intro-text p {
  font-size: 14px;
  line-height: 1.8;
  color: var(--tmb-text);
  margin: 0 0 24px;
}

.manual-reader__links h3 {
  font-size: 13px;
  font-weight: 600;
  margin: 0 0 8px;
  color: var(--tmb-text);
}

.manual-reader__link-item {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  font-size: 13px;
  color: var(--tmb-blue-link);
}

.manual-reader__link-item:hover {
  text-decoration: underline;
}

/* Steps area */
.manual-reader__steps-area {
  position: relative;
  background: var(--tmb-bg);
  padding: 40px 32px 48px;
  min-height: 400px;
}

.manual-reader__toc-btn {
  position: fixed;
  left: 24px;
  top: 50%;
  transform: translateY(-50%);
  z-index: 10;
  display: flex;
  align-items: center;
  gap: 6px;
  height: var(--tmb-control-height);
  padding: 0 14px;
  border: 1px solid var(--tmb-border);
  border-radius: var(--tmb-radius-pill);
  background: var(--tmb-surface);
  font-size: 12px;
  color: var(--tmb-text);
  cursor: pointer;
  box-shadow: var(--tmb-shadow-md);
}

.manual-reader__toc-btn.open {
  background: var(--tmb-navy);
  color: #fff;
  border-color: var(--tmb-navy);
}

.manual-reader__toc-panel {
  position: fixed;
  left: 24px;
  top: 50%;
  transform: translateY(-50%);
  z-index: 11;
  width: 280px;
  max-height: 400px;
  overflow-y: auto;
  background: var(--tmb-surface);
  border: 1px solid var(--tmb-border);
  border-radius: var(--tmb-radius-md);
  box-shadow: var(--tmb-shadow-lg);
  padding: 8px 0;
  margin-left: 100px;
}

.manual-reader__toc-item {
  display: block;
  width: 100%;
  padding: 10px 16px;
  border: none;
  background: transparent;
  text-align: left;
  font-size: 12px;
  color: var(--tmb-text);
  cursor: pointer;
  line-height: 1.5;
}

.manual-reader__toc-item:hover {
  background: var(--tmb-border-light);
}

.manual-reader__toc-num {
  display: block;
  font-size: 10px;
  color: var(--tmb-text-muted);
  margin-bottom: 2px;
}

.manual-reader__steps {
  max-width: 900px;
  margin: 0 auto;
}

.manual-reader__step {
  display: flex;
  gap: 0;
  margin-bottom: 32px;
}

.manual-reader__timeline {
  width: 72px;
  flex-shrink: 0;
  display: flex;
  justify-content: center;
  position: relative;
}

.manual-reader__timeline::before {
  content: '';
  position: absolute;
  top: 0;
  bottom: -32px;
  left: 50%;
  width: 2px;
  background: #c5cae9;
  transform: translateX(-50%);
}

.manual-reader__step:last-child .manual-reader__timeline::before {
  bottom: 0;
}

.manual-reader__step-badge {
  position: relative;
  z-index: 1;
  width: 52px;
  height: 52px;
  border-radius: 50%;
  background: #505766;
  color: #fff;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
  margin-top: 16px;
  box-shadow: 2px 0 0 #f0f2f5;
}

.manual-reader__step-badge::after {
  content: '';
  position: absolute;
  right: -8px;
  top: 50%;
  transform: translateY(-50%);
  border: 6px solid transparent;
  border-left-color: #505766;
}

.manual-reader__step-badge-label {
  font-size: 8px;
  font-weight: 600;
  letter-spacing: 0.05em;
  line-height: 1;
}

.manual-reader__step-badge-num {
  font-size: 18px;
  font-weight: 700;
  line-height: 1.1;
}

.manual-reader__step-card {
  flex: 1;
  background: var(--tmb-surface);
  border-radius: var(--tmb-radius-md);
  box-shadow: var(--tmb-shadow-sm);
  border: 1px solid var(--tmb-border-light);
  padding: 24px 28px;
  min-width: 0;
}

.manual-reader__step-title {
  font-size: 16px;
  font-weight: 700;
  color: var(--tmb-text);
  margin: 0 0 20px;
  line-height: 1.5;
}

.manual-reader__step-body {
  display: flex;
  gap: 24px;
}

.manual-reader__step-image {
  width: 50%;
  flex-shrink: 0;
}

.manual-reader__step-image img {
  width: 100%;
  border-radius: 4px;
  display: block;
}

.manual-reader__step-image-placeholder {
  width: 100%;
  height: 200px;
  background: #f5f5f5;
  border-radius: 4px;
  display: flex;
  align-items: center;
  justify-content: center;
}

.manual-reader__step-desc {
  flex: 1;
  min-width: 0;
}

.manual-reader__step-desc p {
  font-size: 14px;
  line-height: 1.8;
  color: var(--tmb-text);
  margin: 0;
}

.manual-reader__step-footer {
  display: flex;
  justify-content: flex-end;
  margin-top: 16px;
  padding-top: 12px;
}

.manual-reader__step-comment {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  border: none;
  background: transparent;
  font-size: 12px;
  color: var(--tmb-text-muted);
  cursor: pointer;
  padding: 4px 8px;
  border-radius: 4px;
}

.manual-reader__step-comment:hover {
  background: #f5f5f5;
  color: var(--tmb-text-secondary);
}

.manual-reader__step-comment-count {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  min-width: 18px;
  height: 18px;
  padding: 0 5px;
  border-radius: var(--tmb-radius-pill);
  background: var(--tmb-blue-soft);
  color: var(--tmb-blue);
  font-size: 11px;
  font-weight: 600;
}

/* Comment section */
.manual-reader__comment-section {
  max-width: 900px;
  margin: 24px auto 0;
  padding-top: 8px;
}

.manual-reader__comment-list {
  display: flex;
  flex-direction: column;
  gap: 12px;
  margin-bottom: 20px;
}

.manual-reader__comment-item {
  padding: 14px 16px;
  background: var(--tmb-surface);
  border: 1px solid var(--tmb-border-light);
  border-radius: var(--tmb-radius-md);
}

.manual-reader__comment-item-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  margin-bottom: 8px;
}

.manual-reader__comment-author {
  display: flex;
  align-items: center;
  gap: 8px;
  min-width: 0;
}

.manual-reader__comment-avatar {
  width: 24px;
  height: 24px;
  border-radius: 50%;
  background: var(--tmb-border-light);
  display: inline-flex;
  align-items: center;
  justify-content: center;
  color: var(--tmb-text-muted);
  flex-shrink: 0;
}

.manual-reader__comment-name {
  font-size: 13px;
  font-weight: 600;
  color: var(--tmb-text);
}

.manual-reader__comment-date {
  font-size: 12px;
  color: var(--tmb-text-muted);
}

.manual-reader__comment-delete {
  border: none;
  background: transparent;
  font-size: 12px;
  color: var(--tmb-text-muted);
  cursor: pointer;
  padding: 4px 8px;
  border-radius: var(--tmb-radius-sm);
}

.manual-reader__comment-delete:hover {
  color: #dc2626;
  background: #fef2f2;
}

.manual-reader__comment-step {
  margin: 0 0 6px;
  font-size: 12px;
  color: var(--tmb-blue);
  font-weight: 500;
}

.manual-reader__comment-body {
  margin: 0;
  font-size: 14px;
  line-height: 1.7;
  color: var(--tmb-text);
  white-space: pre-wrap;
}

.manual-reader__comment-empty {
  margin: 0 0 16px;
  font-size: 13px;
  color: var(--tmb-text-muted);
}

.manual-reader__toast {
  position: fixed;
  bottom: 24px;
  left: 50%;
  transform: translateX(-50%);
  z-index: 100;
  padding: 10px 20px;
  background: var(--tmb-navy);
  color: #fff;
  font-size: 13px;
  border-radius: var(--tmb-radius-pill);
  box-shadow: var(--tmb-shadow-lg);
  pointer-events: none;
}

.manual-reader__comment-header {
  display: flex;
  align-items: center;
  gap: 6px;
  font-size: 14px;
  font-weight: 600;
  color: var(--tmb-text);
  margin-bottom: 12px;
}

.manual-reader__comment-input {
  width: 100%;
  padding: 14px 16px;
  border: 1px solid var(--tmb-border);
  border-radius: var(--tmb-radius-sm);
  background: var(--tmb-surface);
  font-size: 13px;
  font-family: inherit;
  line-height: 1.6;
  resize: vertical;
  outline: none;
}

.manual-reader__comment-input::placeholder {
  color: var(--tmb-text-muted);
}

.manual-reader__comment-input:focus {
  border-color: var(--tmb-blue);
}

.manual-reader__comment-actions {
  display: flex;
  justify-content: flex-end;
  gap: 12px;
  margin-top: 10px;
}

.manual-reader__comment-clear {
  border: none;
  background: transparent;
  font-size: 13px;
  color: var(--tmb-blue-link);
  cursor: pointer;
  padding: 6px 12px;
}

.manual-reader__comment-submit {
  height: var(--tmb-control-height);
  padding: 0 20px;
  border: none;
  border-radius: var(--tmb-radius-sm);
  background: var(--tmb-border);
  font-size: 13px;
  color: #fff;
  cursor: pointer;
}

.manual-reader__comment-submit:not(:disabled) {
  background: var(--tmb-blue);
  cursor: pointer;
}

.manual-reader__comment-submit:disabled {
  cursor: default;
}

/* Footer */
.manual-reader__footer {
  background: var(--tmb-navy);
  color: rgba(255, 255, 255, 0.7);
  text-align: center;
  font-size: 11px;
  padding: 16px;
}

@media (max-width: 768px) {
  .manual-reader__header,
  .manual-reader__intro {
    padding-left: 24px;
    padding-right: 24px;
  }

  .manual-reader__intro {
    flex-direction: column;
  }

  .manual-reader__intro-image {
    width: 100%;
  }

  .manual-reader__steps-area {
    padding: 24px 16px;
  }

  .manual-reader__step-body {
    flex-direction: column;
  }

  .manual-reader__step-image {
    width: 100%;
  }

  .manual-reader__topbar-right .manual-reader__outline-btn {
    display: none;
  }

  .manual-reader__toc-btn {
    left: 8px;
  }
}
</style>
