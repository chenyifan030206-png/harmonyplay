import { registerHooks } from 'node:module'
registerHooks({
  resolve(spec,ctx,next) {
    if(spec.startsWith('.') && ctx.parentURL?.endsWith('.ts') && !spec.endsWith('.ts')) spec+='.ts'
    return next(spec,ctx)
  },
  load(url,ctx,next) {
    if(!url.endsWith('.ts')) return next(url,ctx)
    const result=next(url,{...ctx,format:'module-typescript'})
    // Shared sources also use ArkTS interface imports. Strip type-only names for host ESM.
    const source=Buffer.from(result.source).toString().replace(/import \{([^}]+)\} from/g,(_,names)=>
      'import { '+names.split(',').map(s=>s.trim()).filter(n=>!['Hash','Settings','EventRow','Port','Issue','Frozen','Observation'].includes(n)).join(',')+' } from')
    return {...result,source}
  }
})
