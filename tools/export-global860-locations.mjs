// From the client root: node tools/export-global860-locations.mjs <server directory>
import { readFileSync, readdirSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { walk } from './walk-otb.mjs'

if (!process.argv[2]) throw Error('Expected the global860 server directory')
const data = join(process.argv[2], 'data')
const towns = [], lockers = [], rows = []
const distance = (a, b) => Math.hypot(a.x - b.x, a.y - b.y)
function add(name, kind, point, town = '', appearance = '') {
  const { x, y, z } = point
  if (!name || ![x, y, z].every(Number.isInteger) || z < 0 || z > 15 || x <= 0 || y <= 0)
    throw Error('Invalid location: ' + name)
  rows.push([name, kind, town, x, y, z, appearance].join('|'))
}

// Town temple positions and depot lockers from the actual map, not a newer atlas.
walk(join(data, 'world/global860.otbm'), {
  wants: t => t === 13 || t === 4 || t === 5 || t === 6,
  read(t, p, parent) {
    if (t === 13) {
      const i = 6 + p.readUInt16LE(4)
      const town = { name: p.toString('utf8', 6, i), x: p.readUInt16LE(i), y: p.readUInt16LE(i+2), z: p[i+4] }
      towns.push(town)
      add(town.name, 'Temple', town)
    }
    if (t === 4) return { x: p.readUInt16LE(), y: p.readUInt16LE(2), z: p[4] }
    if (t === 5) return { x: parent.x + p[0], y: parent.y + p[1], z: parent.z }
    if (t === 6 && parent && p.readUInt16LE() >= 3497 && p.readUInt16LE() <= 3500 && p[2] === 10)
      lockers.push(parent)
  }
})

function nearbyTown(pos) {
  const town = towns.reduce((a, b) => distance(a, pos) < distance(b, pos) ? a : b)
  return distance(town, pos) <= 110 ? town.name : ''
}

// One real locker per group on each floor.
while (lockers.length) {
  const group = [lockers.pop()]
  for (const point of group) {
    for (let i = lockers.length - 1; i >= 0; i--) {
      if (point.z === lockers[i].z && distance(point, lockers[i]) <= 12)
        group.push(...lockers.splice(i, 1))
    }
  }
  const sum = p => group.reduce((n, q) => n + distance(p, q), 0)
  const center = group.reduce((a, b) => sum(a) < sum(b) ? a : b)
  add('Depot', 'Depot', center, nearbyTown(center))
}

const npcs = new Map()
const npcRoot = join(data, 'npc/crystalserver')
for (const file of readdirSync(npcRoot, { recursive: true }).sort()) {
  if (!file.endsWith('.lua')) continue
  const source = readFileSync(join(npcRoot, file), 'utf8').replace(/--[^\n]*/g, '')
  // The spawn name can differ from the displayed name (e.g. Captain Max (Calassa)).
  const name = source.match(/Game\.createNpcType\(\s*(["'])(.*?)\1\s*\)/)?.[2]
    ?? source.match(/local\s+internalNpcName\s*=\s*(["'])(.*?)\1/)?.[2]
  if (!name) continue
  const outfit = source.match(/npcConfig\.outfit\s*=\s*\{([^}]*)\}/)?.[1]
  if (!outfit) continue
  const look = Object.fromEntries([...outfit.matchAll(/look(\w+)\s*=\s*(\d+)/g)].map(m => [m[1], Number(m[2])]))
  // A single item ID represents lookTypeEx. Creature records include their colours and addons.
  const appearance = look.TypeEx || (look.Type && ['Type', 'Head', 'Body', 'Legs', 'Feet', 'Addons', 'Mount']
    .map(key => look[key] ?? 0).join(','))
  let kind = 'NPC'
  if (/:parseBank(?:Messages)?\(/.test(source)) kind = 'Bank'
  else if (/^travel[\\/]/.test(file)) kind = 'Boat'
  else if (/addTravelKeyword\(|:addDestination\(/.test(source)) kind = 'Travel'
  else if (/npcConfig\.shop\s*=/.test(source)) {
    kind = /itemName\s*=\s*"[^"]*potion"/i.test(source) ? 'Potions' : 'Shop'
  }
  npcs.set(name.toLowerCase(), { kind, appearance })
}

const xml = readFileSync(join(data, 'world/global860-spawn.xml'), 'utf8').replace(/<!--[\s\S]*?-->/g, '')
const attrs = s => Object.fromEntries([...s.matchAll(/(\w+)="([^"]*)"/g)].map(m => [m[1], m[2]]))
let center
for (const [, type, raw] of xml.matchAll(/<(spawn|npc)\s+([^>]+)>/gi)) {
  if (type.toLowerCase() === 'spawn') {
    center = raw
    continue
  }
  const { centerx, centery, centerz } = attrs(center)
  const { name, x, y } = attrs(raw)
  const pos = { x: +centerx + Number(x || 0), y: +centery + Number(y || 0), z: +centerz }
  const npc = npcs.get(name.toLowerCase())
  if (!npc?.appearance) throw Error('Missing NPC appearance: ' + name)
  add(name, npc.kind, pos, nearbyTown(pos), npc.appearance)
}
const output = [...new Set(rows)].sort()
const counts = {}
for (const row of output) {
  const kind = row.split('|')[1]
  counts[kind] = (counts[kind] || 0) + 1
}
console.log(output.length, counts)
writeFileSync('modules/game_cyclopedia/tab/map/global860.txt', output.join('\n') + '\n')
