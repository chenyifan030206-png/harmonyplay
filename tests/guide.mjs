import { readFileSync } from 'node:fs'
import { test } from 'node:test'
import assert from 'node:assert/strict'

const read = file => readFileSync(new URL('../' + file, import.meta.url), 'utf8').replaceAll('\r\n','\n')
const page = read('entry/src/main/ets/pages/Index.ets')
const guide = page.split('  guidePage() {')[1].split('\n  build()')[0]
const instructions = read('docs/USER_GUIDE_ZH.md').split('\n参考：')[0].trim()
const home = page.split('  home() {')[1].split('\n  @Builder')[0]

test('the guide opens directly, scrolls vertically, and supports both buttons and system back', () => {
  assert.match(home, /this.action\('中文操作指南',\(\)=>\{this.go\(6\)\}/)
  assert.match(page, /Scroll\(this.scroller\)[\s\S]+this.tab===6\) \{this.guidePage\(\)\}/)
  assert.equal(page.match(/this.action\('返回首页',\(\)=>\{this.go\(0\)\}/g)?.length,2)
  assert.match(page, /onBackPress\(\):boolean \{\s*if\(this.tab!==6\) return false\s*this.go\(0\)\s*return true/)
  assert.match(page, /this.scroller.scrollTo\(\{xOffset:0,yOffset:0\}\)/)
  assert.match(page, /wordBreak\(WordBreak.BREAK_WORD\)/)
})

test('bundled instructions match the Chinese guide and use existing labels', () => {
  const text = Array.from(guide.matchAll(/this\.(heading|hint)\('([^']*)'\)|this\.(heading|hint)\("([^"]*)"\)/g),
    ([,kind1,s1,kind2,s2],index) => (index===0?'# ':(kind1||kind2)==='heading'?'## ':'') + (s1||s2))
  assert.ok(text.length >= 15)
  assert.equal(text.join('\n\n'),instructions)
  const native = instructions.split('## 仅供兼容 Android')[0]
  const visible = page.replace(guide,'')
  for (const [,label] of native.matchAll(/「([^」]+)」/g)) {
    assert.ok(visible.includes("'"+label+"'") || visible.includes(label+"  '"),label)
  }
})

test('native instructions stay offline, with Android setup separated', () => {
  assert.doesNotMatch(guide,/https?:|this\.(send|fetchConfig|refreshNet|account|start|scan)\(/)
  assert.match(instructions,/原生 HarmonyPlay 不依赖 Shizuku/)
  assert.doesNotMatch(instructions.split('## 仅供兼容 Android')[0],/无线调试|配对码配对设备/)
  assert.match(instructions,/不能建立无线 CarPlay 会话/)
  assert.doesNotMatch(page,/import .*shizuku/i)
})

test('starting a field test requires a selection and diagnostics retain the stop action', () => {
  assert.match(page,/this.action\('开始连接测试'.*!this.running && this.target.length>0/)
  assert.match(page,/this.action\('停止测试',.*this.running\)/)
  assert.match(page,/diagnosis\(\) \{\s*this.controls\(\)/)
})
