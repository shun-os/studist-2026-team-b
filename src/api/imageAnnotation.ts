const API_BASE = '/api/v1'

export type AnnotationType = 'rectangle' | 'arrow' | 'text'

export interface Annotation {
  type: AnnotationType
  x?: number
  y?: number
  width?: number
  height?: number
  label?: string
  from?: [number, number]
  to?: [number, number]
  text?: string
}

export interface ImageAnnotationResult {
  annotations: Annotation[]
  reason: string
}

interface AnnotateImageParams {
  imageBase64: string
  imageMediaType: string
  stepDescription: string
}

export async function annotateImage(params: AnnotateImageParams): Promise<ImageAnnotationResult> {
  const formData = new FormData()
  formData.append('image_base64', params.imageBase64)
  formData.append('image_media_type', params.imageMediaType)
  formData.append('step_description', params.stepDescription)

  const response = await fetch(`${API_BASE}/manuals/image_annotate`, {
    method: 'POST',
    body: formData,
  })

  if (!response.ok) {
    const body = await response.json().catch(() => ({}))
    throw new Error(body.error ?? '画像編集に失敗しました')
  }

  return response.json()
}

export { fileToBase64 } from '@/utils/file'
