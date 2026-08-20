const API_BASE = '/api/v1'

export interface ManualCandidate {
  title: string
  reason: string
}

export type ImageSearchStatus = 'answer' | 'clarify' | 'unknown'
export type Confidence = 'high' | 'low'

export interface ImageSearchResult {
  status: ImageSearchStatus
  confidence: Confidence
  keywords: string[]
  candidates: ManualCandidate[]
  question: string
  message: string
}

export interface ConversationTurn {
  role: 'user' | 'assistant'
  text: string
}

interface SearchByImageParams {
  imageBase64: string
  imageMediaType: string
  firstMessage: string
  history: ConversationTurn[]
  message: string
}

export async function searchByImage(params: SearchByImageParams): Promise<ImageSearchResult> {
  const formData = new FormData()
  formData.append('image_base64', params.imageBase64)
  formData.append('image_media_type', params.imageMediaType)
  formData.append('first_message', params.firstMessage)
  formData.append('history', JSON.stringify(params.history))
  formData.append('message', params.message)

  const response = await fetch(`${API_BASE}/manuals/image_search`, {
    method: 'POST',
    body: formData,
  })

  if (!response.ok) {
    const body = await response.json().catch(() => ({}))
    throw new Error(body.error ?? '画像検索に失敗しました')
  }

  return response.json()
}

export function fileToBase64(file: File): Promise<{ base64: string; mediaType: string }> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader()
    reader.onload = () => {
      const result = reader.result as string
      const base64 = result.slice(result.indexOf(',') + 1)
      resolve({ base64, mediaType: file.type })
    }
    reader.onerror = () => reject(reader.error)
    reader.readAsDataURL(file)
  })
}
