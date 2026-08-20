import { existsSync, readFileSync } from 'node:fs'
import { createRequire } from 'node:module'

const require = createRequire(import.meta.url)
const sharp = require('sharp')

const [inputPath, annotationsPath, outputPath] = process.argv.slice(2)

if (!inputPath || !annotationsPath || !outputPath) {
  console.error('Usage: node scripts/annotate-image.mjs <input> <annotations.json> <output>')
  process.exit(1)
}

const FONT_CANDIDATES = [
  '/System/Library/Fonts/ヒラギノ角ゴシック W6.ttc',
  '/System/Library/Fonts/Supplemental/Arial Unicode.ttf',
  '/System/Library/Fonts/ヒラギノ丸ゴ ProN W4.ttc',
  '/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc',
  '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc',
  '/usr/share/fonts/truetype/noto/NotoSansCJK-Regular.ttc',
]

function findFont() {
  return FONT_CANDIDATES.find((path) => existsSync(path)) ?? null
}

function escapeXml(value) {
  return String(value ?? '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;')
}

function clamp(value, min = 0, max = 1) {
  const number = Number(value)
  if (!Number.isFinite(number)) return min
  return Math.min(max, Math.max(min, number))
}

function boxFromRelative(raw) {
  let x = Number(raw.x)
  let y = Number(raw.y)
  let w = Number(raw.width)
  let h = Number(raw.height)
  if (![x, y, w, h].every(Number.isFinite) || w <= 0 || h <= 0) return null
  x = clamp(x)
  y = clamp(y)
  w = clamp(w, 0.015, 1 - x)
  h = clamp(h, 0.015, 1 - y)
  if (w * h > 0.72) return null
  return { x, y, w, h }
}

function estimateTextWidth(text, fontSize) {
  let width = 0
  for (const char of String(text)) {
    width += char.match(/[ -~]/) ? fontSize * 0.56 : fontSize * 1.02
  }
  return width
}

// Occupied regions (label pills, badges) so later elements avoid overlapping
// earlier ones.
const occupied = []

function overlaps(a, b) {
  return a.x < b.x + b.w && a.x + a.w > b.x && a.y < b.y + b.h && a.y + a.h > b.y
}

function reserve(rect, kind = 'ui') {
  occupied.push({ ...rect, kind })
}

function isFree(rect, { ignoreBoxes = false } = {}) {
  return !occupied.some((other) => {
    if (ignoreBoxes && other.kind === 'box') return false
    return overlaps(rect, other)
  })
}

// Draw a label pill anchored to a pixel-space box. Picks the first placement
// with enough room: above, below, right, inside-top.
function labelPill(label, px, color, ctx) {
  const { width, height, fontSize } = ctx
  const padX = Math.round(fontSize * 0.5)
  const pillW = Math.min(width - 16, estimateTextWidth(label, fontSize) + padX * 2)
  const pillH = Math.round(fontSize * 1.62)
  const gap = Math.round(fontSize * 0.42)
  const clampX = (value) => Math.min(Math.max(8, value), width - pillW - 8)

  const candidates = [
    { x: clampX(px.x), y: px.y - pillH - gap, pointer: 'down' },
    { x: clampX(px.x), y: px.y + px.h + gap, pointer: 'up' },
    { x: px.x + px.w + gap, y: px.y + Math.max(0, px.h / 2 - pillH / 2), pointer: 'left' },
    { x: clampX(px.x + gap), y: px.y + gap, pointer: 'none', inside: true },
  ]
  let spot = candidates.find(
    (candidate) =>
      candidate.x >= 6 &&
      candidate.y >= 6 &&
      candidate.x + pillW <= width - 6 &&
      candidate.y + pillH <= height - 6 &&
      isFree(
        { x: candidate.x, y: candidate.y, w: pillW, h: pillH },
        { ignoreBoxes: Boolean(candidate.inside) },
      ),
  )
  if (!spot) {
    spot = { x: clampX(px.x), y: Math.min(Math.max(6, px.y - pillH - gap), height - pillH - 6), pointer: 'none' }
  }
  reserve({ x: spot.x, y: spot.y, w: pillW, h: pillH })

  const parts = []
  const pointerSize = Math.round(fontSize * 0.42)
  if (spot.pointer === 'down') {
    const tipX = Math.min(Math.max(spot.x + pointerSize * 2, px.x + Math.min(px.w / 2, pillW / 2)), spot.x + pillW - pointerSize * 2)
    parts.push(
      `<polygon points="${tipX - pointerSize},${spot.y + pillH - 1} ${tipX + pointerSize},${spot.y + pillH - 1} ${tipX},${spot.y + pillH + pointerSize}" fill="${color}" />`,
    )
  } else if (spot.pointer === 'up') {
    const tipX = Math.min(Math.max(spot.x + pointerSize * 2, px.x + Math.min(px.w / 2, pillW / 2)), spot.x + pillW - pointerSize * 2)
    parts.push(
      `<polygon points="${tipX - pointerSize},${spot.y + 1} ${tipX + pointerSize},${spot.y + 1} ${tipX},${spot.y - pointerSize}" fill="${color}" />`,
    )
  }
  parts.push(
    `<rect x="${spot.x}" y="${spot.y}" width="${pillW}" height="${pillH}" rx="${Math.round(pillH * 0.28)}" fill="${color}" stroke="rgba(255,255,255,0.92)" stroke-width="${Math.max(1.5, fontSize * 0.08)}" />`,
    `<text x="${spot.x + pillW / 2}" y="${spot.y + pillH / 2 + fontSize * 0.36}" text-anchor="middle" fill="#fff" font-size="${fontSize}" font-family="${ctx.fontFamily}" font-weight="700">${escapeXml(label)}</text>`,
  )
  return parts
}

// Rounded rectangle with a white casing underneath so the frame stays visible
// on any background.
function framedRect(px, color, ctx, { dashed = false } = {}) {
  const { stroke } = ctx
  const rx = Math.max(6, Math.min(px.w, px.h) * 0.06)
  const dash = dashed ? ` stroke-dasharray="${stroke * 3} ${stroke * 2}"` : ''
  return [
    `<rect x="${px.x}" y="${px.y}" width="${px.w}" height="${px.h}" rx="${rx}" fill="none" stroke="rgba(255,255,255,0.9)" stroke-width="${stroke * 2.1}" />`,
    `<rect x="${px.x}" y="${px.y}" width="${px.w}" height="${px.h}" rx="${rx}" fill="none" stroke="${color}" stroke-width="${stroke}"${dash} />`,
  ]
}

// Dim everything except the target box (spotlight emphasis).
function spotlight(px, color, ctx) {
  const { width, height } = ctx
  const rx = Math.max(8, Math.min(px.w, px.h) * 0.08)
  const hole =
    `M${px.x + rx},${px.y} h${px.w - 2 * rx} a${rx},${rx} 0 0 1 ${rx},${rx} v${px.h - 2 * rx} ` +
    `a${rx},${rx} 0 0 1 -${rx},${rx} h-${px.w - 2 * rx} a${rx},${rx} 0 0 1 -${rx},-${rx} ` +
    `v-${px.h - 2 * rx} a${rx},${rx} 0 0 1 ${rx},-${rx} z`
  return [
    `<path d="M0,0 h${width} v${height} h-${width} z ${hole}" fill="rgba(15,23,42,0.42)" fill-rule="evenodd" />`,
    ...framedRect(px, color, ctx),
  ]
}

// Arrow pointing at the box from the side with the most free space. The
// geometry is fully derived from the verified box, so the tip always lands on
// the target.
function arrowTo(px, color, ctx) {
  const { width, height, stroke, fontSize } = ctx
  const cx = px.x + px.w / 2
  const cy = px.y + px.h / 2
  const room = [
    { side: 'left', space: px.x, tip: [px.x - stroke, cy], dir: [-1, 0.35] },
    { side: 'right', space: width - (px.x + px.w), tip: [px.x + px.w + stroke, cy], dir: [1, 0.35] },
    { side: 'top', space: px.y, tip: [cx, px.y - stroke], dir: [0.35, -1] },
    { side: 'bottom', space: height - (px.y + px.h), tip: [cx, px.y + px.h + stroke], dir: [0.35, 1] },
  ]
  const best = room.sort((a, b) => b.space - a.space)[0]
  const length = Math.max(fontSize * 3.2, Math.min(best.space * 0.62, Math.min(width, height) * 0.2))
  const norm = Math.hypot(best.dir[0], best.dir[1])
  const ux = best.dir[0] / norm
  const uy = best.dir[1] / norm
  const tail = [
    clamp(best.tip[0] + ux * length, 10, width - 10),
    clamp(best.tip[1] + uy * length, 10, height - 10),
  ]
  const [x1, y1] = tail
  const [x2, y2] = best.tip
  const angle = Math.atan2(y2 - y1, x2 - x1)
  const headLen = Math.max(stroke * 4.2, fontSize * 0.9)
  const headW = headLen * 0.72
  const bx = x2 - Math.cos(angle) * headLen
  const by = y2 - Math.sin(angle) * headLen
  const leftX = bx + Math.sin(angle) * headW / 2
  const leftY = by - Math.cos(angle) * headW / 2
  const rightX = bx - Math.sin(angle) * headW / 2
  const rightY = by + Math.cos(angle) * headW / 2
  const shaftEndX = x2 - Math.cos(angle) * headLen * 0.82
  const shaftEndY = y2 - Math.sin(angle) * headLen * 0.82

  reserve({ x: Math.min(x1, x2) - 4, y: Math.min(y1, y2) - 4, w: Math.abs(x2 - x1) + 8, h: Math.abs(y2 - y1) + 8 })
  return {
    parts: [
      `<line x1="${x1}" y1="${y1}" x2="${shaftEndX}" y2="${shaftEndY}" stroke="rgba(255,255,255,0.9)" stroke-width="${stroke * 2.4}" stroke-linecap="round" />`,
      `<polygon points="${x2},${y2} ${leftX},${leftY} ${rightX},${rightY}" fill="rgba(255,255,255,0.9)" stroke="rgba(255,255,255,0.9)" stroke-width="${stroke * 1.1}" stroke-linejoin="round" />`,
      `<line x1="${x1}" y1="${y1}" x2="${shaftEndX}" y2="${shaftEndY}" stroke="${color}" stroke-width="${stroke * 1.3}" stroke-linecap="round" />`,
      `<polygon points="${x2},${y2} ${leftX},${leftY} ${rightX},${rightY}" fill="${color}" />`,
    ],
    tail: { x: x1, y: y1, ux, uy },
  }
}

function ellipseAround(px, color, ctx) {
  const { stroke, width, height } = ctx
  const cx = px.x + px.w / 2
  const cy = px.y + px.h / 2
  const margin = stroke * 2.2
  const rx = Math.min(px.w / 2 + stroke * 2, cx - margin, width - cx - margin)
  const ry = Math.min(px.h / 2 + stroke * 2, cy - margin, height - cy - margin)
  return [
    `<ellipse cx="${cx}" cy="${cy}" rx="${rx}" ry="${ry}" fill="none" stroke="rgba(255,255,255,0.9)" stroke-width="${stroke * 2.1}" />`,
    `<ellipse cx="${cx}" cy="${cy}" rx="${rx}" ry="${ry}" fill="none" stroke="${color}" stroke-width="${stroke}" />`,
  ]
}

function numberBadge(text, anchors, color, ctx) {
  const { width, height, fontSize } = ctx
  const r = Math.max(16, fontSize * 0.92)
  const candidates = (Array.isArray(anchors) ? anchors : [anchors]).map((anchor) => ({
    cx: clamp(anchor.x, r + 6, width - r - 6),
    cy: clamp(anchor.y, r + 6, height - r - 6),
  }))
  const spot =
    candidates.find(({ cx, cy }) =>
      isFree({ x: cx - r, y: cy - r, w: r * 2, h: r * 2 }, { ignoreBoxes: true }),
    ) ?? candidates[0]
  const { cx, cy } = spot
  reserve({ x: cx - r, y: cy - r, w: r * 2, h: r * 2 })
  return [
    `<circle cx="${cx}" cy="${cy}" r="${r}" fill="${color}" stroke="rgba(255,255,255,0.95)" stroke-width="${Math.max(2, fontSize * 0.12)}" />`,
    `<text x="${cx}" y="${cy + fontSize * 0.36}" text-anchor="middle" fill="#fff" font-size="${fontSize}" font-family="${ctx.fontFamily}" font-weight="700">${escapeXml(text)}</text>`,
  ]
}

function buildSvg(annotations, width, height, fontFamily, fontHref) {
  const minDim = Math.min(width, height)
  const fontSize = Math.max(19, Math.round(minDim * 0.038))
  const stroke = Math.max(3.5, Math.round(minDim * 0.0062))
  const ctx = { width, height, fontSize, stroke, fontFamily }
  const fontFace = fontHref
    ? `<defs><style>@font-face{font-family:'AnnotateJP';src:url('${fontHref}');}</style></defs>`
    : ''
  const dimLayer = []
  const shapeLayer = []
  const textLayer = []

  const boxes = annotations.filter(
    (item) => item && ['rectangle', 'highlight'].includes(item.type) && boxFromRelative(item),
  )
  const firstBox = boxes[0] ? boxFromRelative(boxes[0]) : null

  annotations.forEach((raw) => {
    const type = raw?.type
    const color = escapeXml(raw?.color || '#EF4444')

    if (type === 'rectangle' || type === 'highlight') {
      const box = boxFromRelative(raw)
      if (!box) return
      const px = { x: box.x * width, y: box.y * height, w: box.w * width, h: box.h * height }
      const style = raw.style || (type === 'highlight' ? 'spotlight' : 'box')
      reserve(px, 'box')

      if (style === 'spotlight') {
        dimLayer.push(...spotlight(px, color, ctx))
      } else if (style === 'circle') {
        shapeLayer.push(...ellipseAround(px, color, ctx))
      } else if (style === 'arrow') {
        const arrow = arrowTo(px, color, ctx)
        shapeLayer.push(...arrow.parts)
        if (raw.label) {
          const anchorBox = {
            x: arrow.tail.x + arrow.tail.ux * 10 - 10,
            y: arrow.tail.y + (arrow.tail.uy >= 0 ? 8 : -8),
            w: 20,
            h: 0,
          }
          textLayer.push(...labelPill(String(raw.label), anchorBox, color, ctx))
          raw.__labelDrawn = true
        }
      } else {
        shapeLayer.push(...framedRect(px, color, ctx))
      }
      if (raw.label && !raw.__labelDrawn) {
        textLayer.push(...labelPill(String(raw.label), px, color, ctx))
      }
    } else if (type === 'circle') {
      const cx = clamp(raw.x) * width
      const cy = clamp(raw.y) * height
      const r = clamp(raw.r ?? 0.08, 0.02, 0.4) * minDim
      shapeLayer.push(
        `<circle cx="${cx}" cy="${cy}" r="${r}" fill="none" stroke="rgba(255,255,255,0.9)" stroke-width="${stroke * 2.1}" />`,
        `<circle cx="${cx}" cy="${cy}" r="${r}" fill="none" stroke="${color}" stroke-width="${stroke}" />`,
      )
    } else if (type === 'arrow' && Array.isArray(raw.from) && Array.isArray(raw.to)) {
      const x1 = clamp(raw.from[0]) * width
      const y1 = clamp(raw.from[1]) * height
      const x2 = clamp(raw.to[0]) * width
      const y2 = clamp(raw.to[1]) * height
      const angle = Math.atan2(y2 - y1, x2 - x1)
      const headLen = Math.max(stroke * 4.2, fontSize * 0.9)
      const bx = x2 - Math.cos(angle) * headLen
      const by = y2 - Math.sin(angle) * headLen
      const leftX = bx + Math.sin(angle) * headLen * 0.36
      const leftY = by - Math.cos(angle) * headLen * 0.36
      const rightX = bx - Math.sin(angle) * headLen * 0.36
      const rightY = by + Math.cos(angle) * headLen * 0.36
      shapeLayer.push(
        `<line x1="${x1}" y1="${y1}" x2="${bx}" y2="${by}" stroke="rgba(255,255,255,0.9)" stroke-width="${stroke * 2.4}" stroke-linecap="round" />`,
        `<line x1="${x1}" y1="${y1}" x2="${bx}" y2="${by}" stroke="${color}" stroke-width="${stroke * 1.3}" stroke-linecap="round" />`,
        `<polygon points="${x2},${y2} ${leftX},${leftY} ${rightX},${rightY}" fill="${color}" stroke="rgba(255,255,255,0.9)" stroke-width="${stroke * 0.5}" stroke-linejoin="round" />`,
      )
    } else if (type === 'text' && raw.text) {
      const text = String(raw.text)
      const x = clamp(raw.x) * width
      const y = clamp(raw.y) * height
      const boxW = estimateTextWidth(text, fontSize) + fontSize
      const boxH = fontSize * 1.7
      const bx = Math.min(Math.max(8, x), width - boxW - 8)
      const by = Math.min(Math.max(8, y), height - boxH - 8)
      reserve({ x: bx, y: by, w: boxW, h: boxH })
      textLayer.push(
        `<rect x="${bx}" y="${by}" width="${boxW}" height="${boxH}" rx="${boxH * 0.28}" fill="rgba(15,23,42,0.85)" stroke="rgba(255,255,255,0.85)" stroke-width="${Math.max(1.5, fontSize * 0.08)}" />`,
        `<text x="${bx + boxW / 2}" y="${by + boxH / 2 + fontSize * 0.36}" text-anchor="middle" fill="#fff" font-size="${fontSize}" font-family="${fontFamily}" font-weight="700">${escapeXml(text)}</text>`,
      )
    } else if (type === 'number') {
      const text = String(raw.text || '1')
      let anchors
      if (Number.isFinite(Number(raw.x)) && Number.isFinite(Number(raw.y)) && !raw.auto_anchor) {
        anchors = [{ x: clamp(raw.x) * width, y: clamp(raw.y) * height }]
      } else if (firstBox) {
        // Pin the step number to a free corner of the target box so it reads
        // as part of the callout instead of floating in a fixed position.
        const bx = firstBox.x * width
        const by = firstBox.y * height
        const bw = firstBox.w * width
        const bh = firstBox.h * height
        anchors = [
          { x: bx + bw, y: by },
          { x: bx, y: by },
          { x: bx + bw, y: by + bh },
          { x: bx, y: by + bh },
        ]
      } else {
        anchors = [{ x: width * 0.07, y: height * 0.08 }]
      }
      textLayer.push(...numberBadge(text, anchors, color, ctx))
    }
  })

  const items = [fontFace, ...dimLayer, ...shapeLayer, ...textLayer]
  return `<svg width="${width}" height="${height}" viewBox="0 0 ${width} ${height}" xmlns="http://www.w3.org/2000/svg">${items.join('')}</svg>`
}

async function main() {
  const annotations = JSON.parse(readFileSync(annotationsPath, 'utf8'))
  const oriented = await sharp(inputPath).rotate().toBuffer({ resolveWithObject: true })
  const width = oriented.info.width
  const height = oriented.info.height
  if (!width || !height) {
    throw new Error('画像サイズを取得できませんでした')
  }

  const fontPath = findFont()
  const fontFamily = fontPath ? 'AnnotateJP, sans-serif' : 'sans-serif'
  const fontHref = fontPath ? `file://${encodeURI(fontPath)}` : null
  const svg = buildSvg(
    Array.isArray(annotations) ? annotations : [],
    width,
    height,
    fontFamily,
    fontHref,
  )

  await sharp(oriented.data)
    .composite([{ input: Buffer.from(svg), top: 0, left: 0 }])
    .jpeg({ quality: 90 })
    .toFile(outputPath)
}

main().catch((error) => {
  console.error(error instanceof Error ? error.message : String(error))
  process.exit(1)
})
