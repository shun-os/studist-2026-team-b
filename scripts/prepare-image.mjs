import { createRequire } from 'node:module'

const require = createRequire(import.meta.url)
const sharp = require('sharp')

const [inputPath, outputPath] = process.argv.slice(2)
if (!inputPath || !outputPath) {
  process.exit(1)
}

const info = await sharp(inputPath).rotate().jpeg({ quality: 92 }).toFile(outputPath)
if (!info.width || !info.height) {
  process.exit(1)
}

process.stdout.write(`${info.width} ${info.height}`)
