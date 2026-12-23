import net from '@ohos.net.connection'
import wifi from '@ohos.wifiManager'
import { BusinessError } from '@kit.BasicServicesKit'
import { inspectWifi } from 'libharmonyplay.so'
import { journal, mono } from '../diagnostics/GateLog'

class Link {
  generation:number
  netId:number
  iface:string
  flags:number
  constructor(generation:number, netId:number, iface:string, flags:number) {
    this.generation=generation
    this.netId=netId
    this.iface=iface
    this.flags=flags
  }
}

export class WifiLeaseManager {
  private generation=0
  private watch?:net.NetConnection
  private candidate=-1
  private lease?:Link
  private busy=false
  private async uniqueWifi():Promise<net.NetHandle|undefined> {
    const matches:net.NetHandle[]=[]
    for (const h of await net.getAllNets()) {
      const caps=await net.getNetCapabilities(h)
      if (caps.bearerTypes.includes(net.NetBearType.BEARER_WIFI)) matches.push(h)
    }
    if (matches.length>1) throw new Error('WIFI_AMBIGUOUS')
    return matches[0]
  }
  private async read(g:number):Promise<Link|undefined> {
    const h=await this.uniqueWifi()
    if (!h || h.netId<=0) return undefined
    const p=await net.getConnectionProperties(h)
    const flags=await inspectWifi(h.netId)
    const next=await this.uniqueWifi()
    if (g!==this.generation || !next || next.netId!==h.netId || flags<0 ||
        !p.interfaceName || (await net.getConnectionProperties(next)).interfaceName!==p.interfaceName) {
      throw new Error('NETWORK_CHANGED')
    }
    return new Link(g,h.netId,p.interfaceName,flags)
  }
  async summary():Promise<string> {
    const link=await this.read(this.generation)
    if (!link) return '当前没有可识别的 WLAN 网络'
    const flags=link.flags
    journal.note('LOCAL_WIFI_FLAGS',flags)
    return '本机 WLAN · 地址 / 直连路由 / UDP 绑定\nIPv4  '+this.describe(flags)+'\nIPv6 链路本地  '+this.describe(flags>>3)
  }
  private describe(bits:number):string {
    return ((bits&1)?'有':'无')+' / '+((bits&2)?'有':'未确认')+' / '+((bits&4)?'已读回':'未确认')
  }
  // Only callable with a current verified handoff. No SSID/PSK persistence or manual endpoint entry.
  async acquire(ssid:string,psk:string,security:string,lost:()=>void):Promise<Link> {
    if (this.busy || this.watch || !ssid || !psk || !['PSK','SAE'].includes(security)) throw new Error('INVALID_HANDOFF')
    this.busy=true
    const g=++this.generation
    try {
      const id=await wifi.addCandidateConfig({ssid:ssid,preSharedKey:psk,securityType:security==='SAE'?wifi.WifiSecurityType.WIFI_SEC_TYPE_SAE:wifi.WifiSecurityType.WIFI_SEC_TYPE_PSK})
      if (id<0) throw new Error('CANDIDATE_DENIED')
      if (this.generation!==g) { await wifi.removeCandidateConfig(id); throw new Error('CANCELLED') }
      this.candidate=id
      await wifi.connectToCandidateConfigWithUserAction(id)
      if(g!==this.generation) throw new Error('CANCELLED')
      const w=net.createNetConnection({netCapabilities:{bearerTypes:[net.NetBearType.BEARER_WIFI]}})
      await new Promise<void>((resolve,reject) => w.register((err:BusinessError) => {
        if(err) reject(err)
        else resolve()
      }))
      if(g!==this.generation) {w.unregister(()=>{});throw new Error('CANCELLED')}
      this.watch=w
      let revision=0
      const retire=(id:number):void => {
        revision++
        if(g===this.generation && this.lease?.netId===id) {
          this.invalidate()
          lost()
        }
      }
      w.on('netLost',(h:net.NetHandle) => retire(h.netId))
      w.on('netConnectionPropertiesChange',(p:net.NetConnectionPropertyInfo) => retire(p.netHandle.netId))
      w.on('netAvailable',(h:net.NetHandle) => {
        revision++
        if(this.lease && h.netId!==this.lease.netId) retire(this.lease.netId)
      })
      const deadline=mono()+12000
      while(g===this.generation && mono()<deadline) {
        // A loss or property change before lease publication must invalidate
        // the in-flight snapshot too, even if the replacement reuses the SSID.
        const snapshot=revision
        if((await wifi.getLinkedInfo()).ssid===ssid && g===this.generation) {
          const link=await this.read(g).catch((err:Error)=>{
            if (snapshot===revision || g!==this.generation || err.message==='WIFI_AMBIGUOUS') throw err
            return undefined
          })
          if(link && ((link.flags&7)===7 || (link.flags&56)===56) &&
             (await wifi.getLinkedInfo()).ssid===ssid && g===this.generation && snapshot===revision) {
            this.lease=link
            return link
          }
        }
        if(g===this.generation && snapshot!==revision) journal.note('WIFI_SNAPSHOT_CHANGED')
        await new Promise<void>(resolve=>setTimeout(resolve,300))
      }
      throw new Error('NO_SAME_LINK_ROUTE')
    } catch(e) {
      if(g===this.generation) this.invalidate()
      throw e as Error
    } finally {this.busy=false}
  }
  invalidate():void {
    this.generation++
    this.lease=undefined
    try {this.watch?.unregister(()=>{})} catch { journal.note('WATCH_CLOSE_FAILED') }
    this.watch=undefined
    try {
      if(this.candidate>=0) wifi.removeCandidateConfig(this.candidate).catch(()=>journal.note('CANDIDATE_CLOSE_FAILED'))
    } catch { journal.note('CANDIDATE_CLOSE_FAILED') }
    this.candidate=-1
  }
}
export const network=new WifiLeaseManager()
