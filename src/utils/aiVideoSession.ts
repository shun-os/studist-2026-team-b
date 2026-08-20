export interface AiVideoStepClip {
  start_time: number
  end_time: number
  remove_audio?: boolean
}

export interface AiVideoSession {
  manualId: number
  videoObjectUrl: string
  duration: number
  clips: AiVideoStepClip[]
}

let session: AiVideoSession | null = null

export function storeAiVideoSession(
  manualId: number,
  videoFile: File,
  clips: AiVideoStepClip[],
  duration = 0,
): void {
  clearAiVideoSession()
  session = {
    manualId,
    videoObjectUrl: URL.createObjectURL(videoFile),
    duration,
    clips: clips.map((clip) => ({
      start_time: clip.start_time,
      end_time: clip.end_time,
      remove_audio: clip.remove_audio ?? false,
    })),
  }
}

export function getAiVideoSession(manualId: number): AiVideoSession | null {
  if (session?.manualId === manualId) return session
  return null
}

export function updateAiVideoClip(
  manualId: number,
  clipIndex: number,
  update: Partial<AiVideoStepClip>,
): boolean {
  if (session?.manualId !== manualId) return false
  const clip = session.clips[clipIndex]
  if (!clip) return false
  Object.assign(clip, update)
  return true
}

export function clearAiVideoSession(): void {
  if (session?.videoObjectUrl) {
    URL.revokeObjectURL(session.videoObjectUrl)
  }
  session = null
}
