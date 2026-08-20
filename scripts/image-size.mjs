import { createRequire } from 'node:module'

const require = createRequire(import.meta.url)
const sharp = require('sharp')

const inputPath = process.argv[2]
if (!inputPath) {
  process.exit(1)
}

const { info } = await sharp(inputPath).rotate().toBuffer({ resolveWithObject: true })
if (!info.width || !info.height) {
  process.exit(1)
}

process.stdout.write(`${info.width} ${info.height}`)
