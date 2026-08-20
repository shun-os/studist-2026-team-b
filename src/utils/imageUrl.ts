/**
 * Active Storage の redirect URL は fetch 時に別オリジンへリダイレクトされ CORS で失敗する。
 * 同一オリジン proxy パスに変換してから取得する。
 */
export function normalizeImageFetchUrl(src: string): string {
  let path = src

  if (path.startsWith('http://localhost:3001')) {
    path = path.replace('http://localhost:3001', '')
  } else if (path.startsWith('http://127.0.0.1:3001')) {
    path = path.replace('http://127.0.0.1:3001', '')
  }

  path = path.replace('/blobs/redirect/', '/blobs/proxy/')

  return path
}

export async function fetchImageAsDataUrl(src: string): Promise<string> {
  if (src.startsWith('data:') || src.startsWith('blob:')) return src

  const path = normalizeImageFetchUrl(src)
  const response = await fetch(path, { credentials: 'same-origin' })

  if (!response.ok) {
    throw new Error(`画像の取得に失敗しました (${response.status})`)
  }

  const blob = await response.blob()
  return await new Promise<string>((resolve, reject) => {
    const reader = new FileReader()
    reader.onload = () => resolve(reader.result as string)
    reader.onerror = () => reject(new Error('画像の読み込みに失敗しました'))
    reader.readAsDataURL(blob)
  })
}
