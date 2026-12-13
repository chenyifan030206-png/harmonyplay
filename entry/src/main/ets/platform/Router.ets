import net from '@ohos.net.connection'
import socket from '@ohos.net.socket'
import http from '@ohos.net.http'
import wifi from '@ohos.wifiManager'
import { ResponseData } from '../github/Queue'

export class Router {
  private car:net.NetHandle | undefined=undefined
  private cell:boolean=false
  private online:boolean=false
  private useCell:boolean=false
  signature:string=''
  async refresh():Promise<string[]> {
    const found:string[]=[]
    let cell=false
    let online=false
    let localOnly=false
    const handles=await net.getAllNets()
    for(const h of handles) {
      const c=await net.getNetCapabilities(h)
      const valid=c.networkCap?.includes(net.NetCap.NET_CAPABILITY_VALIDATED)===true
      if(c.bearerTypes.includes(net.NetBearType.BEARER_CELLULAR)) {
        found.push('CELL')
        if(valid) cell=true
      }
      if(c.bearerTypes.includes(net.NetBearType.BEARER_WIFI)) {
        found.push('WLAN')
        if(!valid) localOnly=true
      }
      if(valid) online=true
    }
    this.useCell=localOnly && cell
    this.cell=cell
    this.online=online
    if(online) found.push('VALIDATED')
    try { found.push(wifi.isWifiActive()?'WIFI_ON':'WIFI_OFF') } catch { found.push('NET_UNKNOWN') }
    const sig=found.join('|')
    if(this.signature && sig!==this.signature) found.push('NET_CHANGED')
    this.signature=sig
    return found
  }
  // Only a verified handoff can supply this handle. Never guess from SSID or first WLAN.
  async bindCar(h:net.NetHandle,s:socket.TCPSocket|socket.UDPSocket):Promise<void> {
    const c=await net.getNetCapabilities(h)
    if(!c.bearerTypes.includes(net.NetBearType.BEARER_WIFI)) throw new Error('NO_WLAN')
    await h.bindSocket(s)
    this.car=h
  }
  release():void { this.car=undefined }
  async fetch(url:string,headers:Object,body:string='',config:boolean=false):Promise<ResponseData> {
    await this.refresh()
    if(!this.online) throw new Error('OFFLINE')
    const client=http.createHttp()
    try {
      const options:http.HttpRequestOptions={
        method:body?http.RequestMethod.POST:http.RequestMethod.GET,header:headers,
        maxRedirects:0,usingCache:false,connectTimeout:8000,readTimeout:16000,
        pathPreference:(this.useCell || (this.cell && this.car!==undefined))?'primaryCellular':'auto',
        maxLimit:config?8192:5242880,expectDataType:http.HttpDataType.STRING
      }
      if(body) options.extraData=body
      const r=await client.request(url,options)
      const meta=r.header as Record<string,string>
      const delay=Number(meta['retry-after'] || '0')*1000
      const reset=Number(meta['x-ratelimit-reset'] || '0')*1000-Date.now()
      return {status:r.responseCode,text:r.result as string,
        retry:Math.max(0,Number.isFinite(delay)?delay:0,Number.isFinite(reset)?reset:0)}
    } finally { client.destroy() }
  }
}
export const router=new Router()
