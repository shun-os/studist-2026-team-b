export const ALLOWED_IMAGE_TYPES = ['image/jpeg', 'image/png', 'image/webp'] as const
export const MAX_IMAGE_BYTES = 5 * 1024 * 1024

export function validateImageFile(file: File): string | null {
  if (!ALLOWED_IMAGE_TYPES.includes(file.type as (typeof ALLOWED_IMAGE_TYPES)[number])) {
    return 'JPEG、PNG、WebP形式の画像を選択してください。'
  }
  if (file.size > MAX_IMAGE_BYTES) {
    return '画像サイズは5MB以下にしてください。'
  }
  return null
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
