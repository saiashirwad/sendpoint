import { existsSync, readdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join, relative, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import catalog from './catalog.mjs'

export function validate(views) {
  const ids = new Set()
  for (const v of views) {
    if (!/^(card|state)-[a-z0-9-]+$/.test(v.id) || ids.has(v.id))
      throw Error('Invalid or duplicate preview: ' + v.id)
    ids.add(v.id)
    for (const file of [v.source, v.fixture])
      if (!existsSync(file)) throw Error(v.id + ' missing source ' + file)
  }
  for (const v of views)
    for (const target of Object.values(v.actions))
      if (!ids.has(target))
        throw Error(v.id + ' links to unknown preview ' + target)
  return ids
}

function captures(dir) {
  return readdirSync(dir)
    .filter(
      (f) =>
        f.endsWith('.png') &&
        !['all-screens.png', 'all-states.png'].includes(f),
    )
    .map((f) => f.slice(0, -4))
    .sort()
}

function image(root, file, historical = false) {
  const png = readFileSync(file)
  if (
    png.length < 45 ||
    png.toString('hex', 0, 8) !== '89504e470d0a1a0a' ||
    png.toString('ascii', 12, 16) !== 'IHDR' ||
    png.subarray(-8, -4).toString('ascii') !== 'IEND'
  )
    throw Error('Invalid PNG ' + file)
  const width = png.readUInt32BE(16),
    height = png.readUInt32BE(20)
  if (!width || !height || (!historical && Math.max(width, height) > 2000))
    throw Error(`Invalid capture size ${width}×${height} in ${file}`)
  return { path: relative(root, file), width, height }
}

export function build(root, compare, themes, views = catalog) {
  const ids = validate(views)
  const entries = new Map(views.map((v) => [v.id, { ...v, variants: {} }]))
  for (const theme of themes) {
    const sub = theme === 'dark' ? 'dark' : ''
    const dir = join(root, sub)
    const baseline = join(root, '../shots-baseline', sub)
    const diff = join(root, '../shots-compare', sub)
    const now = new Set(captures(dir))
    const old = new Set(
      compare && existsSync(baseline) ? captures(baseline) : [],
    )
    const pixels =
      compare && existsSync(baseline)
        ? JSON.parse(readFileSync(join(diff, 'pixels.json')))
        : {}
    for (const id of now)
      if (!ids.has(id))
        throw Error('Unregistered capture ' + join(dir, id + '.png'))
    for (const id of ids)
      if (!now.has(id)) throw Error('Missing capture ' + join(dir, id + '.png'))
    for (const id of new Set([...now, ...old])) {
      const file = id + '.png'
      if (!entries.has(id))
        entries.set(id, {
          id,
          title: id,
          group: 'Removed',
          kind: 'Removed',
          actions: {},
          variants: {},
        })
      const current = now.has(id) ? image(root, join(dir, file)) : null
      const before = old.has(id)
        ? image(root, join(baseline, file), true)
        : null
      const changedPixels = pixels[file] ?? null
      if (before && current && !Number.isInteger(changedPixels))
        throw Error('No pixel comparison for ' + file)
      const status = !compare
        ? null
        : !before
          ? 'new'
          : !current
            ? 'missing'
            : changedPixels ||
                current.width !== before.width ||
                current.height !== before.height
              ? 'changed'
              : 'unchanged'
      entries.get(id).variants[theme] = {
        current,
        before,
        status,
        changedPixels,
      }
    }
  }
  return { schema: 1, compare, themes, views: [...entries.values()] }
}

if (
  process.argv[1] &&
  resolve(process.argv[1]) === fileURLToPath(import.meta.url)
) {
  const [root, mode] = process.argv.slice(2)
  const compare =
    mode === 'compare' ||
    (mode === 'view' &&
      existsSync(join(root, 'manifest.json')) &&
      JSON.parse(readFileSync(join(root, 'manifest.json'))).compare)
  const manifest = build(
    root,
    compare,
    ['light', 'dark'].includes(mode) ? [mode] : ['light', 'dark'],
  )
  const template = readFileSync(new URL('viewer.html', import.meta.url), 'utf8')
  const html = template.replace('/*MANIFEST*/', () =>
    JSON.stringify(manifest).replaceAll('<', '\\u003c'),
  )
  writeFileSync(
    join(root, 'manifest.json'),
    JSON.stringify(manifest, null, 2) + '\n',
  )
  writeFileSync(join(root, 'index.html'), html)
  console.log(
    `${manifest.views.length} views · ${manifest.themes.join(' + ')} · ${resolve(root, 'index.html')}`,
  )
}
