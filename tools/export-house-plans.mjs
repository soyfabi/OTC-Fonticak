// node tools/export-house-plans.mjs <server directory> [map name]
import { readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'

const [, , server, map = 'global860'] = process.argv
const data = join(server, 'data')

// Both OTB and OTBM use the same escaped node stream. Skip unrelated
// properties without allocating nodes for the entire world.
function walk(file, visit) {
  const bytes = readFileSync(file)
  const stack = []
  for (let i = 4; i < bytes.length;) {
    const marker = bytes[i++]
    if (marker === 0xff) {
      stack.pop()
      continue
    }
    if (marker !== 0xfe) throw Error('Invalid node at ' + (i - 1))
    const type = bytes[i++]
    const start = i
    while (i < bytes.length && bytes[i] < 0xfe) {
      if (bytes[i] === 0xfd) i++
      i++
    }
    const parent = stack.at(-1)
    if (!visit.wants(type, parent)) {
      stack.push(null)
      continue
    }
    let end = start
    for (let p = start; p < i; p++) {
      if (bytes[p] === 0xfd) p++
      bytes[end++] = bytes[p]
    }
    stack.push(visit.read(type, bytes.subarray(start, end), parent))
  }
}

const ids = new Map()
walk(join(data, 'items/items.otb'), {
  wants: (_, parent) => parent !== undefined,
  read(_, props) {
    let id, client
    for (let i = 4; i < props.length;) {
      const attr = props[i]
      const len = props.readUInt16LE(i + 1)
      if (attr === 16) id = props.readUInt16LE(i + 3)
      if (attr === 17) client = props.readUInt16LE(i + 3)
      i += 3 + len
    }
    if (client) ids.set(id, client)
  }
})

const plans = new Map()
walk(join(data, 'world', map + '.otbm'), {
  wants: (type, parent) => type === 4 || type === 14 || (type === 6 && parent?.items),
  read(type, p, parent) {
    if (type === 4) return { x: p.readUInt16LE(), y: p.readUInt16LE(2), z: p[4] }
    if (type === 6) {
      parent.items.push(ids.get(p.readUInt16LE()))
      return
    }
    const id = p.readUInt32LE(2)
    const tile = { x: parent.x + p[0], y: parent.y + p[1], items: [] }
    for (let i = 6; i < p.length;) {
      const attr = p[i++]
      if (attr === 3) i += 4
      else if (attr === 9) {
        tile.items.push(ids.get(p.readUInt16LE(i)))
        i += 2
      } else throw Error('Unknown house attribute ' + attr)
    }
    if (!plans.has(id)) plans.set(id, new Map())
    const floors = plans.get(id)
    if (!floors.has(parent.z)) floors.set(parent.z, [])
    floors.get(parent.z).push(tile)
    return tile
  }
})

const lines = []
for (const [id, floors] of plans) {
  for (const [z, tiles] of floors) {
    tiles.sort((a, b) => a.y - b.y || a.x - b.x)
    const x = Math.min(...tiles.map(t => t.x))
    const y = tiles[0].y
    const cells = tiles.map(t => [t.x - x, t.y - y, ...t.items.filter(Boolean)].join(','))
    lines.push([id, z, x, y, cells.join(';')].join('|'))
  }
}
console.log(plans.size, 'houses,', lines.length, 'floors')
writeFileSync(join('modules/game_cyclopedia/tab/houses', map + '.txt'), lines.join('\n') + '\n')
