import { test } from 'node:test'
import { readFileSync } from 'node:fs'
import assert from 'node:assert/strict'
const read = (path) => readFileSync(new URL('../'+path,import.meta.url),'utf8')
const config = (path) => JSON.parse(read(path))
test('isolated HarmonyOS stage-model application is discoverable', () => {
 const app=config('AppScope/app.json5').app
 const build=config('build-profile.json5')
 const module=config('entry/src/main/module.json5').module
 assert.equal(app.bundleName,'com.chenyifan.harmonyplay.simulator')
 assert.equal(build.app.products[0].runtimeOS,'HarmonyOS')
 assert.equal(build.app.products[0].targetSdkVersion,'26.0.1')
 assert.equal(build.modules[0].srcPath,'./entry')
 assert.equal(module.mainElement,'EntryAbility')
 assert.deepEqual(config('entry/src/main/resources/base/profile/main_pages.json').src,['pages/Index'])
 assert.match(read('entry/src/main/ets/EntryAbility.ets'),/loadContent\('pages\/Index'\)/)
})
test('no requested permissions, bundled signing configuration, or radio and network code', () => {
 assert.deepEqual(config('build-profile.json5').app.signingConfigs,[])
 const module=config('entry/src/main/module.json5').module
 assert.equal(module.requestPermissions,undefined)
 for(const path of ['pages/Index.ets','simulator/Session.ts','EntryAbility.ets']) {
  const source=read('entry/src/main/ets/'+path)
  assert.doesNotMatch(source,/@ohos\.(bluetooth|net|wifi)|@kit\.(ConnectivityKit|NetworkKit)|https?:\/\/|fetch\(/)
 }
})
test('the actual UI entry binds the simulation and discloses the limits', () => {
 const source=read('entry/src/main/ets/pages/Index.ets')
 for(const str of ['开始模拟连接','确认连接虚拟车机','断开模拟连接','查看中文指南','不连接宝马或 Apple CarPlay','仅改变样例状态','onAreaChange','onPageHide']) assert.ok(source.includes(str),str)
 assert.match(source,/this\.session = confirm\(this\.session, Date\.now\(\)\)/)
})
