import assert from 'node:assert/strict'
import { test } from 'node:test'
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { build, validate } from './build.mjs'
import catalog from './catalog.mjs'

const [view] = catalog
const sample = { ...view, actions: {} }
const png = Buffer.from(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  'base64',
)

function fixture(t) {
  const root = mkdtempSync(join(tmpdir(), 'sendpoint-previews-'))
  t.after(() => rmSync(root, { recursive: true, force: true }))
  const dirs = ['shots', 'shots-baseline', 'shots-compare'].map((dir) =>
    join(root, dir),
  )
  for (const dir of dirs) mkdirSync(dir)
  return dirs
}

test('catalog has valid sources, unique ids and closed transitions', () => {
  validate(catalog)
  assert.throws(() => validate([sample, sample]), /duplicate/)
  assert.throws(() => validate([view]), /unknown preview/)
  assert.throws(
    () => validate([{ ...sample, source: 'absent.mbt' }]),
    /missing source/,
  )
})

test('fail loudly on drift, broken files and runaway dimensions', (t) => {
  const [dir] = fixture(t)
  const run = () => build(dir, false, ['light'], [sample])
  assert.throws(run, /Missing capture/)
  const path = join(dir, sample.id + '.png')
  writeFileSync(path, 'broken')
  assert.throws(run, /Invalid PNG/)
  const huge = Buffer.from(png)
  huge.writeUInt32BE(60000, 16)
  writeFileSync(path, huge)
  assert.throws(run, /60000/)
  writeFileSync(path, png)
  assert.deepEqual(run(), run())
  writeFileSync(join(dir, 'card-extra.png'), png)
  assert.throws(run, /Unregistered/)
})

test('compare includes removed views and uses native pixel counts', (t) => {
  const [dir, old, diff] = fixture(t)
  for (const name of ['new', 'same', 'changed', 'missing']) {
    const file = 'card-' + name + '.png'
    if (name !== 'missing') writeFileSync(join(dir, file), png)
    if (name !== 'new') writeFileSync(join(old, file), png)
  }
  const inputs = ['new', 'same', 'changed'].map((name) => ({
    ...sample,
    id: 'card-' + name,
  }))
  const run = () => build(dir, true, ['light'], inputs)
  const report = join(diff, 'pixels.json')
  writeFileSync(report, '{}')
  assert.throws(run, /No pixel comparison/)
  writeFileSync(
    report,
    JSON.stringify({ 'card-same.png': 0, 'card-changed.png': 1 }),
  )
  const variants = run().views.map((v) => v.variants.light)
  assert.deepEqual(
    variants.map((v) => v.status),
    ['new', 'unchanged', 'changed', 'missing'],
  )
  assert.equal(variants[2].changedPixels, 1)
  assert.equal(variants[3].before.path, '../shots-baseline/card-missing.png')
})
