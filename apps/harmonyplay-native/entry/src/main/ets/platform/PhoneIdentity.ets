import { fileIo } from '@kit.CoreFileKit'
import { photoAccessHelper } from '@kit.MediaLibraryKit'
import { image } from '@kit.ImageKit'
import { textRecognition } from '@kit.CoreVisionKit'
import { cryptoFramework } from '@kit.CryptoArchitectureKit'
import { util } from '@kit.ArkTS'

// UI hint only. engine.rs still checks the signed record and full scope on every session.
export function bindingExists(dir:string,target:string):boolean {
  if (!target) return false
  const md=cryptoFramework.createMd('SHA256')
  md.updateSync({data:new util.TextEncoder().encodeInto(target)})
  const digest=md.digestSync().data
  let key=''
  for (let i=0;i<digest.length;i++) key+=digest[i].toString(16).padStart(2,'0')
  return fileIo.accessSync(dir+'/hp-'+key.toUpperCase()+'.pin')
}

function compact(value:string):string {
  return value.toUpperCase().replace(/\s/g,'').replace(/[：-]/g,':')
}
const label=/^(本机|本機|LOCAL)?(蓝牙|藍牙|BLUETOOTH)(MAC)?(地址|位址|ADDRESS):?/

export function phoneAddress(value:string):string {
  const addr=compact(value).replace(label,'')
  if (!/^([A-F0-9]{2}:){5}[A-F0-9]{2}$/.test(addr)) return ''
  if ((parseInt(addr.slice(0,2),16)&1)!==0 || addr==='02:00:00:00:00:00' || addr==='00:00:00:00:00:00') return ''
  return addr
}

class Region {
  left:number=Infinity
  right:number=0
  top:number=Infinity
  bottom:number=0
  value:string
  constructor(line:textRecognition.TextLine) {
    this.value=compact(line.value)
    line.cornerPoints.forEach((point:textRecognition.PixelPoint)=>{
      this.left=Math.min(this.left,point.x)
      this.right=Math.max(this.right,point.x)
      this.top=Math.min(this.top,point.y)
      this.bottom=Math.max(this.bottom,point.y)
    })
  }
  adjacent(other:Region):boolean {
    const height=this.bottom-this.top
    const sameRow=Math.abs(other.top+other.bottom-this.top-this.bottom)<height && other.left>=this.right
    const below=other.top>=this.bottom && other.top-this.bottom<height && Math.abs(other.left-this.left)<height
    return sameRow || below
  }
}

// Never take the first MAC on a page. A separate value must be the only
// neighbouring field beside or immediately below a Bluetooth-specific label.
function extract(result:textRecognition.TextRecognitionResult):string {
  const fields:Region[]=[]
  for (const block of result.blocks) {
    for (const line of block.lines) {
      const field=new Region(line)
      if (field.value && field.bottom>field.top) fields.push(field)
    }
  }
  const labels=fields.filter((field:Region)=>label.test(field.value))
  if (labels.length!==1) return ''
  const title=labels[0]
  if (title.value.replace(label,'')!=='') return phoneAddress(title.value)
  const next=fields.filter((field:Region)=>title.adjacent(field))
  return next.length===1 ? phoneAddress(next[0].value) : ''
}

export async function pickPhoneAddress():Promise<string> {
  const options=new photoAccessHelper.PhotoSelectOptions()
  options.MIMEType=photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE
  options.maxSelectNumber=1
  const picked=await new photoAccessHelper.PhotoViewPicker().select(options)
  if (picked.photoUris.length!==1) return ''
  const file=await fileIo.open(picked.photoUris[0],fileIo.OpenMode.READ_ONLY)
  try {
    const source=image.createImageSource(file.fd)
    try {
      const size=(await source.getImageInfo()).size
      if (size.width<1 || size.height<1 || size.width*size.height>24000000) return ''
      const scale=Math.min(1,2560/Math.max(size.width,size.height))
      const pixels=await source.createPixelMap({desiredSize:{
        width:Math.max(1,Math.round(size.width*scale)),height:Math.max(1,Math.round(size.height*scale))}})
      try {
        if (!await textRecognition.init()) return ''
        try {
          return extract(await textRecognition.recognizeText({pixelMap:pixels}))
        } finally { await textRecognition.release() }
      } finally { await pixels.release() }
    } finally { await source.release() }
  } finally { await fileIo.close(file) }
}
