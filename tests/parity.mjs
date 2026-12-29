import { NodeServices } from '@effect/platform-node'
import { Effect, FileSystem, Option, Path } from 'effect'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { mkdir, mkdtemp, rm, symlink, writeFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'

const executable = resolve(process.argv[2])
const codes = new Map([
  ['NotFound', 'not_found'], ['BadResource', 'bad_resource'], ['BadArgument', 'bad_argument'], ['Unknown', 'other'],
])
const inspect = (plan, convert) => Effect.match(plan, {
  onSuccess: convert,
  onFailure: error => {
    assert.equal(error._tag, 'PlatformError')
    const reason = error.reason._tag
    assert.ok(codes.has(reason), 'unexpected error ' + reason)
    return { error_reason: codes.get(reason) }
  }
})

function reference(inputs) {
  const program = Effect.gen(function* () {
    const fs = yield* FileSystem.FileSystem
    const path = yield* Path.Path
    const rows = []
    for (const { root, relative } of inputs) {
      const file = path.join(root, relative)
      const present = yield* inspect(fs.exists(file), value => value)
      const metadata = yield* inspect(fs.stat(file), info => ({
        kind: info.type.toLowerCase(), size: Number(info.size),
        modified_at_ms: Option.getOrNull(info.mtime)?.getTime() ?? null
      }))
      const content = yield* inspect(fs.readFile(file), bytes => Buffer.from(bytes).toString('base64'))
      const href = yield* path.toFileUrl(file)
      const decoded = yield* path.fromFileUrl(href)
      const sibling = yield* path.fromFileUrl(new URL('./README.md', href))
      rows.push([file, present, metadata, content, href.href, decoded, sibling])
    }
    return rows
  })
  return Effect.runPromise(Effect.provide(program, NodeServices.layer))
}

async function compare(inputs) {
  const expected = await reference(inputs)
  const child = spawnSync(executable, [], {
    input: JSON.stringify(inputs), encoding: 'utf8', maxBuffer: 8 << 20, timeout: 30_000
  })
  assert.ifError(child.error)
  assert.equal(child.status, 0, child.stderr)
  const actual = JSON.parse(child.stdout)
  assert.equal(actual.length, expected.length)
  for (const [i, row] of actual.entries()) assert.deepEqual(row, expected[i], inputs[i].relative)
  assert.deepEqual(await reference(inputs), expected)
  return actual
}

const root = await mkdtemp(join(tmpdir(), 'workspace #%-'))
try {
  await mkdir(join(root, 'nested'))
  await symlink('missing', join(root, 'broken'))
  await symlink('cycle', join(root, 'cycle'))
  const names = ['nested', 'absent', 'broken', 'cycle', 'a/../absent', 'nul\0name']
  for (const length of [0, 1, 2, 3, 127, 128, 4095, 4096, 4097, 65535, 65536]) {
    const file = 'nested/雪 ' + length + '.bin'
    const bytes = Buffer.alloc(length)
    for (let index = 0; index < length; index++) bytes[index] = 255 - (index & 255)
    await writeFile(join(root, file), bytes)
    await symlink(file, join(root, 'link-' + length))
    names.push(file, 'link-' + length, file + '/child', './nested/../' + file)
  }
  const batch = names.map(relative => ({ root, relative }))
  await compare(batch)

  // A denied action should leave no output. Exercise the opposite case as well.
  const targets = ['.claude-denied-write.txt', 'muse-declined.txt'].map(relative => ({ root, relative }))
  for (const present of [false, true, false]) {
    if (present) {
      for (const { relative } of targets) await writeFile(join(root, relative), 'unexpected')
    } else {
      for (const { relative } of targets) await rm(join(root, relative), { force: true })
    }
    const rows = await compare(targets)
    for (const row of rows) assert.equal(row[1], present)
  }
  console.log('Matched and rechecked', batch.length + targets.length * 3, 'workspace cases')
} finally {
  await rm(root, { recursive: true, force: true })
}
