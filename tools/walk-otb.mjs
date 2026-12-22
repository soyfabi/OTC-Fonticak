import { readFileSync } from 'node:fs'

// Both OTB and OTBM use the same escaped node stream. Skip unrelated
// properties without allocating nodes for the entire world.
export function walk(file, visit) {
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
