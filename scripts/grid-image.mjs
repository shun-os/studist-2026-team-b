import { createRequire } from 'node:module'

const require = createRequire(import.meta.url)
const sharp = require('sharp')

const [inputPath, outputPath] = process.argv.slice(2)
if (!inputPath || !outputPath) {
  process.exit(1)
}

const MAJOR = 10
const MINOR = 20
// Claude downscales anything larger internally; sending an already-fitted
// image keeps the grid lines/labels crisp after that resize.
const MAX_EDGE = 1440

const image = sharp(inputPath).rotate().resize({
  width: MAX_EDGE,
  height: MAX_EDGE,
  fit: 'inside',
  withoutEnlargement: true,
})
const { data, info } = await image.toBuffer({ resolveWithObject: true })
const { width, height } = info
if (!width || !height) {
  process.exit(1)
}

const fontSize = Math.max(12, Math.round(Math.min(width, height) * 0.022))
const lines = []
for (let i = 0; i <= MINOR; i++) {
  const t = i / MINOR
  const x = t * width
  const y = t * height
  const major = i % 2 === 0
  const stroke = major ? 'rgba(220,38,38,0.62)' : 'rgba(220,38,38,0.28)'
  lines.push(
    `<line x1="${x}" y1="0" x2="${x}" y2="${height}" stroke="${stroke}" stroke-width="${major ? 1.2 : 0.7}" />`,
    `<line x1="0" y1="${y}" x2="${width}" y2="${y}" stroke="${stroke}" stroke-width="${major ? 1.2 : 0.7}" />`,
  )
}
const labelW = Math.round(fontSize * 1.4)
for (let i = 0; i <= MAJOR; i++) {
  const t = i / MAJOR
  const x = t * width
  const y = t * height
  const label = String(i)
  lines.push(
    `<rect x="${Math.min(x + 2, width - labelW - 2)}" y="2" width="${labelW}" height="${fontSize + 4}" fill="rgba(255,255,255,0.88)" />`,
    `<text x="${Math.min(x + 4, width - labelW)}" y="${fontSize + 2}" fill="#b91c1c" font-size="${fontSize}" font-weight="700">${label}</text>`,
    `<rect x="2" y="${Math.min(y + 2, height - fontSize - 6)}" width="${labelW}" height="${fontSize + 4}" fill="rgba(255,255,255,0.88)" />`,
    `<text x="4" y="${Math.min(y + fontSize + 2, height - 4)}" fill="#b91c1c" font-size="${fontSize}" font-weight="700">${label}</text>`,
  )
}

const svg = `<svg width="${width}" height="${height}" viewBox="0 0 ${width} ${height}" xmlns="http://www.w3.org/2000/svg">${lines.join('')}</svg>`

await sharp(data)
  .composite([{ input: Buffer.from(svg), top: 0, left: 0 }])
  .jpeg({ quality: 90 })
  .toFile(outputPath)
