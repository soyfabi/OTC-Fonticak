// Run from the client root with Node 22+. Each mask is one pixel per surface tile.
// Use the same bounds as zoneRectsBounds in game_cyclopedia/tab/map/map.lua.
import { readFileSync, mkdirSync, writeFileSync } from 'node:fs'
import { crc32, deflateSync, inflateSync } from 'node:zlib'

const dir = 'modules/game_cyclopedia/tab/map'
const map = readFileSync('data/things/860/global860.otmm')
if (map.toString('ascii', 0, 4) !== 'OTMM' || map.readUInt16LE(6) !== 1)
  throw new Error('Expected OTMM v1')

const blocks = new Map()
for (let i = map.readUInt16LE(4); i + 7 <= map.length;) {
  const x = map.readUInt16LE(i), y = map.readUInt16LE(i + 2)
  const size = map.readUInt16LE(i + 5)
  if (map[i + 4] === 7) {
    const tiles = inflateSync(map.subarray(i + 7, i + 7 + size))
    if (tiles.length !== 64 * 64 * 3) throw new Error('Invalid surface block')
    blocks.set(y * 65536 + x, tiles)
  }
  i += 7 + size
}

function land(x, y) {
  const block = blocks.get((y & ~63) * 65536 + (x & ~63))
  const color = block?.[3 * ((y & 63) * 64 + (x & 63)) + 1]
  return color !== undefined && color !== 255 && color !== 51 // empty or water
}

function chunk(type, data) {
  const buf = Buffer.alloc(data.length + 12)
  buf.writeUInt32BE(data.length)
  buf.write(type, 4)
  data.copy(buf, 8)
  buf.writeUInt32BE(crc32(buf.subarray(4, -4)), buf.length - 4)
  return buf
}

function writeMask(id, rects, sid) {
  const left = Math.min(...rects.map(r => r.x)), top = Math.min(...rects.map(r => r.y))
  const width = Math.max(...rects.map(r => r.x + r.w)) - left
  const height = Math.max(...rects.map(r => r.y + r.h)) - top
  const stride = 1 + width * 4
  const pixels = Buffer.alloc(height * stride)
  // Union overlapping subareas before tracing the coast, so the pulse never stacks.
  for (const r of rects) {
    for (let y = r.y; y < r.y + r.h; ++y)
      for (let x = r.x; x < r.x + r.w; ++x) {
        if (sid !== undefined && owners[(y - minY) * span + x - minX] !== sid) continue
        if (land(x, y)) pixels[(y - top) * stride + (x - left) * 4 + 4] = 160
      }
  }
  for (let y = 0; y < height; ++y) {
    for (let x = 0; x < width; ++x) {
      const i = y * stride + x * 4 + 4
      if (!pixels[i]) continue
      if (!x || !y || x === width - 1 || y === height - 1 ||
          !pixels[i - 4] || !pixels[i + 4] || !pixels[i - stride] || !pixels[i + stride])
        pixels[i] = 255
      pixels.fill(255, i - 3, i)
    }
  }
  const header = Buffer.alloc(13)
  header.writeUInt32BE(width)
  header.writeUInt32BE(height, 4)
  header.set([8, 6], 8)
  writeFileSync(dir + '/global860/' + id + '.png', Buffer.concat([
    Buffer.from('89504e470d0a1a0a', 'hex'), chunk('IHDR', header),
    chunk('IDAT', deflateSync(pixels, { level: 9 })), chunk('IEND', Buffer.alloc(0))
  ]))
}

const rects = []
for (const line of readFileSync(dir + '/zones_data.lua', 'utf8').split('\n')) {
  const id = line.match(/areaId=(\d+)/)?.[1]
  if (!id) continue
  const sid = Number(line.match(/sid=(\d+)/)?.[1])
  if (!Number.isInteger(sid) || sid < 1 || sid > 65535) throw new Error('Invalid subarea ID')
  for (const [, x, y, w, h] of line.matchAll(/x=(\d+),y=(\d+),w=(\d+),h=(\d+)/g))
    rects.push({ id, sid, x: +x, y: +y, w: +w, h: +h })
}

// Match cyclopediaAreaIdAtTile: the smallest rectangle wins, then the first
// zone in file order. Assign tiles once, including nested areas like Elvenbane.
const minX = Math.min(...rects.map(r => r.x)), minY = Math.min(...rects.map(r => r.y))
const span = Math.max(...rects.map(r => r.x + r.w)) - minX
const owners = new Uint16Array(span * (Math.max(...rects.map(r => r.y + r.h)) - minY))
for (const r of rects.toSorted((a, b) => a.w * a.h - b.w * b.h)) {
  for (let y = r.y; y < r.y + r.h; ++y) {
    const start = (y - minY) * span + r.x - minX
    for (let i = start; i < start + r.w; ++i) owners[i] ||= r.sid
  }
}

mkdirSync(dir + '/global860/subareas', { recursive: true })
for (const [id, group] of Map.groupBy(rects, r => r.id)) writeMask(id, group)
for (const [sid, group] of Map.groupBy(rects, r => r.sid)) writeMask('subareas/' + sid, group, sid)
