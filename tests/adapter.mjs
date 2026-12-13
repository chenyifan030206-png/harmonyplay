import {readFileSync} from 'node:fs'
import {stripTypeScriptTypes} from 'node:module'
export function adapter(file,names,bindings) {
  const src=readFileSync('entry/src/main/ets/platform/'+file+'.ets','utf8')
    .replace(/^import .*$/gm,'').replace(/^export /gm,'')
  const js=stripTypeScriptTypes(src)
  return Function(...Object.keys(bindings),js+'\nreturn {'+names+'}')( ...Object.values(bindings))
}
