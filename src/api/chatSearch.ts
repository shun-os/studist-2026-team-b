const API_BASE = '/api/v1'

export type ChatSearchStatus = 'answer' | 'unknown'

export interface ChatSearchResult {
  status: ChatSearchStatus
  manual_id: number | null
  reason: string
  message: string
}

export async function chatSearch(query: string): Promise<ChatSearchResult> {
  const response = await fetch(`${API_BASE}/manuals/chat_search`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ query }),
  })

  if (!response.ok) {
    const body = await response.json().catch(() => ({}))
    throw new Error(body.error ?? '検索に失敗しました')
  }

  return response.json()
}
