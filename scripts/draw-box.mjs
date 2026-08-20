import { createRequire } from 'node:module'

const require = createRequire(import.meta.url)
const sharp = require('sharp')

// Draws a candidate box (relative coordinates) plus the 0-10 reading grid on
// the image so a vision model can verify the box position.
const [inputPath, outputPath, xArg, yArg, widthArg, heightArg, maxEdgeArg] = process.argv.slice(2)
const bx = Number(xArg)
const by = Number(yArg)
const bw = Number(widthArg)
const bh = Number(heightArg)

if (!inputPath || !outputPath || ![bx, by, bw, bh].every(Number.isFinite)) {
  console.error('Usage: node scripts/draw-box.mjs <input> <output> <x> <y> <width> <height> [maxEdge]')
  process.exit(1)
}

const MAX_EDGE = Number.isFinite(Number(maxEdgeArg)) && Number(maxEdgeArg) > 0 ? Number(maxEdgeArg) : 1440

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

const lines = []
for (let i = 0; i <= 20; i++) {
  const t = i / 20
  const major = i % 2 === 0
  const stroke = major ? 'rgba(220,38,38,0.55)' : 'rgba(220,38,38,0.24)'
  lines.push(
    `<line x1="${t * width}" y1="0" x2="${t * width}" y2="${height}" stroke="${stroke}" stroke-width="${major ? 1.2 : 0.7}" />`,
    `<line x1="0" y1="${t * height}" x2="${width}" y2="${t * height}" stroke="${stroke}" stroke-width="${major ? 1.2 : 0.7}" />`,
  )
}
const fontSize = Math.max(12, Math.round(Math.min(width, height) * 0.022))
const labelW = Math.round(fontSize * 1.4)
for (let i = 0; i <= 10; i++) {
  const t = i / 10
  lines.push(
    `<rect x="${Math.min(t * width + 2, width - labelW - 2)}" y="2" width="${labelW}" height="${fontSize + 4}" fill="rgba(255,255,255,0.88)" />`,
    `<text x="${Math.min(t * width + 4, width - labelW)}" y="${fontSize + 2}" fill="#b91c1c" font-size="${fontSize}" font-weight="700">${i}</text>`,
    `<rect x="2" y="${Math.min(t * height + 2, height - fontSize - 6)}" width="${labelW}" height="${fontSize + 4}" fill="rgba(255,255,255,0.88)" />`,
    `<text x="4" y="${Math.min(t * height + fontSize + 2, height - 4)}" fill="#b91c1c" font-size="${fontSize}" font-weight="700">${i}</text>`,
  )
}

const px = Math.max(0, Math.min(1, bx)) * width
const py = Math.max(0, Math.min(1, by)) * height
const pw = Math.max(0.01, Math.min(1, bw)) * width
const ph = Math.max(0.01, Math.min(1, bh)) * height
const strokeW = Math.max(3, Math.round(Math.min(width, height) * 0.005))
lines.push(
  `<rect x="${px}" y="${py}" width="${pw}" height="${ph}" fill="none" stroke="rgba(255,255,255,0.9)" stroke-width="${strokeW * 2}" />`,
  `<rect x="${px}" y="${py}" width="${pw}" height="${ph}" fill="none" stroke="#2563EB" stroke-width="${strokeW}" />`,
)

const svg = `<svg width="${width}" height="${height}" viewBox="0 0 ${width} ${height}" xmlns="http://www.w3.org/2000/svg">${lines.join('')}</svg>`

await sharp(data)
  .composite([{ input: Buffer.from(svg), top: 0, left: 0 }])
  .jpeg({ quality: 90 })
  .toFile(outputPath)
