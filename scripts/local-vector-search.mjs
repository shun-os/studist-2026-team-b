import { env, pipeline } from '@xenova/transformers'

env.allowLocalModels = false
const model = process.env.VECTOR_SEARCH_MODEL || 'Xenova/multilingual-e5-small'

async function readStdin() {
  const chunks = []
  for await (const chunk of process.stdin) chunks.push(chunk)
  return Buffer.concat(chunks).toString('utf8')
}

try {
  const payload = JSON.parse(await readStdin())
  const query = String(payload.query || '').trim()
  const documents = Array.isArray(payload.documents) ? payload.documents.map(String) : []
  if (!query) throw new Error('検索語を入力してください')
  const extractor = await pipeline('feature-extraction', model)
  const output = await extractor([`query: ${query}`, ...documents.map((document) => `passage: ${document}`)], { pooling: 'mean', normalize: true })
  const [queryVector, ...documentVectors] = output.tolist()
  const results = documentVectors.map((vector, index) => ({ index, score: queryVector.reduce((sum, value, dimension) => sum + value * vector[dimension], 0) })).sort((left, right) => right.score - left.score).slice(0, 3)
  process.stdout.write(JSON.stringify({ model, results }))
} catch (error) {
  process.stderr.write(error instanceof Error ? error.message : String(error))
  process.exitCode = 1
}
