import { createRouter, createWebHistory } from 'vue-router'
import ManualListView from '@/views/ManualListView.vue'
import ManualView from '@/views/ManualView.vue'
import ManualEditView from '@/views/ManualEditView.vue'
import ManualNewView from '@/views/ManualNewView.vue'
import AiSearchView from '@/views/AiSearchView.vue'
import ImageSearchView from '@/views/ImageSearchView.vue'
import ImageEditingView from '@/views/ImageEditingView.vue'
import ManualBookmarksView from '@/views/ManualBookmarksView.vue'
import PlaceholderView from '@/views/PlaceholderView.vue'

const router = createRouter({
  history: createWebHistory(import.meta.env.BASE_URL),
  routes: [
    {
      path: '/',
      redirect: '/manuals',
    },
    {
      path: '/manuals/ai-search',
      name: 'ai-search',
      component: AiSearchView,
    },
    {
      path: '/manuals/image-search',
      name: 'image-search',
      component: ImageSearchView,
    },
    {
      path: '/manuals/image-editing',
      name: 'image-editing',
      component: ImageEditingView,
    },
    { path: '/manuals/folders', component: PlaceholderView },
    { path: '/manuals/new-arrivals', component: PlaceholderView },
    { path: '/manuals/recent', component: PlaceholderView },
    { path: '/manuals/bookmarks', component: ManualBookmarksView },
    { path: '/manuals/backup', component: PlaceholderView },
    {
      path: '/manuals/new',
      name: 'manual-new',
      component: ManualNewView,
    },
    {
      path: '/manuals/:id/edit',
      name: 'manual-edit',
      component: ManualEditView,
    },
    {
      path: '/manuals/:id',
      name: 'manual',
      component: ManualView,
    },
    {
      path: '/manuals',
      name: 'manual-list',
      component: ManualListView,
    },
    {
      path: '/studio',
      redirect: { path: '/manuals/new', query: { source: 'ai-video' } },
    },
    { path: '/portal', component: PlaceholderView },
    { path: '/training', component: PlaceholderView },
    { path: '/workflow/request', component: PlaceholderView },
    { path: '/workflow/approve', component: PlaceholderView },
    { path: '/reports', component: PlaceholderView },
  ],
})

export default router
