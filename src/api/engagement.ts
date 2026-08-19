const VIEWER_ID_KEY = 'tmb_viewer_id'

export function getViewerId(): string {
  let id = localStorage.getItem(VIEWER_ID_KEY)
  if (!id) {
    id = crypto.randomUUID()
    localStorage.setItem(VIEWER_ID_KEY, id)
  }
  return id
}

export function getViewerName(): string {
  return localStorage.getItem('tmb_viewer_name') || 'ゲストユーザー'
}

export function setViewerName(name: string): void {
  localStorage.setItem('tmb_viewer_name', name.trim() || 'ゲストユーザー')
}

function apiHeaders(): HeadersInit {
  return {
    'Content-Type': 'application/json',
    'X-Viewer-Id': getViewerId(),
  }
}

export interface Comment {
  id: number
  body: string
  author_name: string
  step_id: number | null
  step_title: string | null
  created_at: string
  is_mine: boolean
}

export interface Engagement {
  bookmarked: boolean
  good_job_count: number
  good_job_by_me: boolean
  comment_count: number
  comments: Comment[]
}

export async function getEngagement(manualId: number | string): Promise<Engagement> {
  const response = await fetch(`/api/v1/manuals/${manualId}/engagement`, {
    headers: apiHeaders(),
  })
  if (!response.ok) throw new Error('Failed to fetch engagement')
  return response.json()
}

export async function toggleBookmark(manualId: number | string): Promise<{ bookmarked: boolean }> {
  const response = await fetch(`/api/v1/manuals/${manualId}/bookmarks/toggle`, {
    method: 'POST',
    headers: apiHeaders(),
  })
  if (!response.ok) throw new Error('Failed to toggle bookmark')
  return response.json()
}

export async function toggleGoodJob(
  manualId: number | string,
): Promise<{ good_job_by_me: boolean; good_job_count: number }> {
  const response = await fetch(`/api/v1/manuals/${manualId}/good_jobs/toggle`, {
    method: 'POST',
    headers: apiHeaders(),
  })
  if (!response.ok) throw new Error('Failed to toggle good job')
  return response.json()
}

export async function createComment(
  manualId: number | string,
  body: string,
  stepId?: number | null,
): Promise<Comment> {
  const response = await fetch(`/api/v1/manuals/${manualId}/comments`, {
    method: 'POST',
    headers: apiHeaders(),
    body: JSON.stringify({
      comment: {
        body,
        author_name: getViewerName(),
        step_id: stepId ?? null,
      },
    }),
  })
  if (!response.ok) {
    const data = await response.json().catch(() => ({}))
    throw new Error(data.errors?.join(', ') || 'Failed to create comment')
  }
  return response.json()
}

export async function deleteComment(manualId: number | string, commentId: number): Promise<void> {
  const response = await fetch(`/api/v1/manuals/${manualId}/comments/${commentId}`, {
    method: 'DELETE',
    headers: apiHeaders(),
  })
  if (!response.ok) throw new Error('Failed to delete comment')
}

export async function getBookmarkedManuals() {
  const response = await fetch('/api/v1/bookmarks', { headers: apiHeaders() })
  if (!response.ok) throw new Error('Failed to fetch bookmarks')
  return response.json()
}
