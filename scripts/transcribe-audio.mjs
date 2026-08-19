import { readFileSync } from 'node:fs'
import { pipeline } from '@xenova/transformers'
import wavefile from 'wavefile'

const audioPath = process.argv[2]
const language = process.argv[3] || 'japanese'

if (!audioPath) {
  console.error('Usage: node scripts/transcribe-audio.mjs <audio.wav>')
  process.exit(1)
}

function loadAudio(audioFilePath) {
  const buffer = readFileSync(audioFilePath)
  const wav = new wavefile.WaveFile(buffer)
  wav.toBitDepth('32f')

  let audioData = wav.getSamples()
  if (Array.isArray(audioData)) {
    audioData = audioData[0]
  }

  return audioData
}

async function main() {
  const transcriber = await pipeline(
    'automatic-speech-recognition',
    'Xenova/whisper-small',
  )

  const audio = loadAudio(audioPath)
  const result = await transcriber(audio, {
    chunk_length_s: 30,
    stride_length_s: 5,
    language,
    task: 'transcribe',
    return_timestamps: true,
  })

  const segments = (result.chunks || [])
    .map((chunk) => ({
      start: Number(chunk.timestamp?.[0] ?? 0),
      end: Number(chunk.timestamp?.[1] ?? 0),
      text: String(chunk.text || '').trim(),
    }))
    .filter((segment) => segment.text.length > 0)

  process.stdout.write(
    JSON.stringify({
      text: String(result.text || '').trim(),
      segments,
    }),
  )
}

main().catch((error) => {
  console.error(error instanceof Error ? error.message : String(error))
  process.exit(1)
})
