// Run only on a clean release worktree before ohpm install, no keys or credentials.
import { execFileSync } from 'node:child_process'
import { readFileSync, writeFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
const cwd = fileURLToPath(new URL('../', import.meta.url))
const git = (...args) => execFileSync('git', args, {cwd,encoding:'utf8'}).trim()
if (git('status','--porcelain','--','.')) throw Error('Use a clean native source worktree')
const source = git('rev-parse','--verify','HEAD')
const file = new URL('../entry/src/main/ets/probe/GateLog.ets', import.meta.url)
const before = readFileSync(file,'utf8')
const stamped = before.replace("sourceCommit: string = 'UNKNOWN'", "sourceCommit: string = '"+source+"'")
if (stamped === before || !/^[a-f0-9]{40}$/.test(source)) throw Error('Missing input commit')
writeFileSync(file, stamped)
console.log('Native build input: '+source)
