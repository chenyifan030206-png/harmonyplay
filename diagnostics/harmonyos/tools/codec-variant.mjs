// Prepare an isolated SDK-native project, without changing or copying local signing material.
import { copyFileSync, mkdirSync, writeFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const base = fileURLToPath(new URL('../', import.meta.url))
const out = join(base, 'dist', 'native-codec')
mkdirSync(dirname(out), { recursive: true })
mkdirSync(out) // refuse to overwrite a project that may contain local developer signing setup
function copy(src, dest = src) {
  const target = join(out, dest)
  mkdirSync(dirname(target), { recursive: true })
  copyFileSync(join(base, src), target)
}
for (const name of ['.gitignore','AppScope/app.json5','AppScope/resources/base/media/lab.svg',
  'AppScope/resources/base/element/string.json','hvigorfile.ts','hvigor/hvigor-config.json5',
  'oh-package.json5','entry/hvigorfile.ts','entry/src/main/module.json5',
  'entry/src/main/resources/base/profile/main_pages.json','entry/src/main/resources/base/element/string.json',
  'entry/src/main/resources/base/element/color.json','entry/src/main/ets/EntryAbility.ets',
  'entry/src/main/ets/pages/Index.ets','entry/src/main/ets/pages/HandoffPanel.ets',
  'entry/src/main/ets/probe/WifiHandoff.ets','entry/src/main/ets/probe/Handoff.ts','entry/src/main/ets/probe/LinkFamily.ts','entry/src/main/ets/probe/Observations.ts',
  'entry/src/main/ets/probe/NativeProbes.ets','entry/src/main/ets/probe/AudioCheck.ets','tools/cloud-build.sh']) {
  copy(name)
}
for (const root of ['AppScope/resources/base/media/', 'entry/src/main/resources/base/media/']) {
  for (const file of ['linkprobe_foreground.png','linkprobe_background.png','linkprobe_layered.json']) copy(root+file)
}
// Keep this profile signing-free even after a developer enables automatic signing on the base HAP.
const project = {
  app:{signingConfigs:[],products:[{ name:'default',targetSdkVersion:'26.0.1',compatibleSdkVersion:'6.1.1(24)',
    runtimeOS:'HarmonyOS',buildOption:{ strictMode:{caseSensitiveCheck:true,useNormalizedOHMUrl:true} }}],
    buildModeSet:[{name:'debug'},{name:'release'}]},
  modules:[{name:'entry',srcPath:'./entry',targets:[{name:'default',applyToProducts:['default']}]}]
}
const profile = {apiType:'stageMode',targets:[{name:'default'}],buildOption:{
  externalNativeOptions:{path:'./src/main/cpp/CMakeLists.txt', arguments:'',cppFlags:''}
}}
const pkg = {name:'entry',version:'0.2.6',dependencies:{'libhpcodec.so':'file:./src/main/cpp/types/hpcodec'}}
for (const [path,obj] of [['build-profile.json5',project],['entry/build-profile.json5',profile],['entry/oh-package.json5',pkg]]) {
  writeFileSync(join(out,path),JSON.stringify(obj,null,2)+'\n')
}
for (const name of ['CMakeLists.txt','native_query.cpp','types/hpcodec/Index.d.ts','types/hpcodec/oh-package.json5']) {
  copy('codec-variant/cpp/' + name, 'entry/src/main/cpp/' + name)
}
copy('codec-variant/Codec.ets','entry/src/main/ets/probe/Codec.ets')
console.log('Generated dist/native-codec (sources only, not a HAP).')
