const API_BASE = '/api/v1'

export interface GeneratedStep {
  title: string
  description: string
  position: number
  start_time: number
  end_time: number
  thumbnail_base64: string
}

export interface StudioAnalysisResult {
  title: string
  description: string
  duration: number
  ai_enhanced?: boolean
  ai_warning?: string | null
  transcript_available?: boolean
  steps: GeneratedStep[]
}

export interface StudioHistoryItem {
  id: string
  title: string
  createdAt: string
  stepCount: number
  manualId?: number
}

const HISTORY_KEY = 'tmb_studio_history'

export function getStudioHistory(): StudioHistoryItem[] {
  try {
    const raw = localStorage.getItem(HISTORY_KEY)
    return raw ? (JSON.parse(raw) as StudioHistoryItem[]) : []
  } catch {
    return []
  }
}

export function addStudioHistory(item: StudioHistoryItem): void {
  const history = [item, ...getStudioHistory()].slice(0, 20)
  localStorage.setItem(HISTORY_KEY, JSON.stringify(history))
}

export async function analyzeVideo(
  video: File,
  prompt?: string,
  options?: { splitMethod?: string; language?: string },
): Promise<StudioAnalysisResult> {
  const formData = new FormData()
  formData.append('video', video)
  if (prompt?.trim()) {
    formData.append('prompt', prompt.trim())
  }
  if (options?.splitMethod) {
    formData.append('split_method', options.splitMethod)
  }
  if (options?.language) {
    formData.append('language', options.language)
  }

  const response = await fetch(`${API_BASE}/studio/analyze`, {
    method: 'POST',
    body: formData,
  })

  if (!response.ok) {
    const data = await response.json().catch(() => ({}))
    throw new Error(data.error || '動画の解析に失敗しました')
  }

  return response.json()
}

function base64ToFile(dataUrl: string, filename: string): File {
  const parts = dataUrl.split(',')
  const header = parts[0] ?? ''
  const base64 = parts[1] ?? ''
  const mime = header.match(/:(.*?);/)?.[1] || 'image/jpeg'
  const binary = atob(base64)
  const bytes = new Uint8Array(binary.length)
  for (let i = 0; i < binary.length; i += 1) {
    bytes[i] = binary.charCodeAt(i)
  }
  return new File([bytes], filename, { type: mime })
}

export async function saveStudioManual(input: {
  title: string
  description: string
  steps: GeneratedStep[]
  folder?: string
}): Promise<{ id: number }> {
  const formData = new FormData()
  formData.append('manual[title]', input.title)
  formData.append('manual[description]', input.description)
  if (input.folder) {
    formData.append('manual[tag_names][]', input.folder)
  }
  formData.append(
    'manual[steps_attributes]',
    JSON.stringify(
      input.steps.map((step) => ({
        title: step.title,
        description: step.description,
        position: step.position,
      })),
    ),
  )

  const firstStep = input.steps[0]
  if (firstStep?.thumbnail_base64) {
    formData.append(
      'manual[thumbnail]',
      base64ToFile(firstStep.thumbnail_base64, 'thumbnail.jpg'),
    )
  }

  input.steps.forEach((step) => {
    if (step.thumbnail_base64) {
      formData.append(
        `step_images[${step.position}]`,
        base64ToFile(step.thumbnail_base64, `step-${step.position}.jpg`),
      )
    }
  })

  const response = await fetch(`${API_BASE}/manuals`, {
    method: 'POST',
    body: formData,
  })

  if (!response.ok) {
    const data = await response.json().catch(() => ({}))
    throw new Error(data.errors?.join(', ') || 'マニュアルの保存に失敗しました')
  }

  const manual = await response.json()
  return { id: manual.id }
}

export interface ImageAnnotation {
  type: string
  x?: number
  y?: number
  width?: number
  height?: number
  r?: number
  text?: string
  label?: string
  color?: string
  from?: number[]
  to?: number[]
}

export interface AnnotatedImage {
  position: number
  annotations: ImageAnnotation[]
  image_base64: string
}

export async function annotateImage(input: {
  imageBase64: string
  title?: string
  description?: string
  stepNumber?: number
  instruction?: string
}): Promise<AnnotatedImage> {
  const response = await fetch(`${API_BASE}/studio/annotate_image`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      image_base64: input.imageBase64,
      title: input.title,
      description: input.description,
      step_number: input.stepNumber,
      instruction: input.instruction,
    }),
  })

  if (!response.ok) {
    const data = await response.json().catch(() => ({}))
    throw new Error(data.error || '画像のAI編集に失敗しました')
  }

  return response.json()
}

export async function annotateImages(
  items: Array<{
    position: number
    imageBase64: string
    title?: string
    description?: string
    stepNumber?: number
  }>,
  instruction?: string,
): Promise<AnnotatedImage[]> {
  const response = await fetch(`${API_BASE}/studio/annotate_images`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      instruction,
      items: items.map((item) => ({
        position: item.position,
        image_base64: item.imageBase64,
        title: item.title,
        description: item.description,
        step_number: item.stepNumber,
      })),
    }),
  })

  if (!response.ok) {
    const data = await response.json().catch(() => ({}))
    throw new Error(data.error || '画像のAI編集に失敗しました')
  }

  const payload = await response.json()
  return Array.isArray(payload.images) ? payload.images : []
}
