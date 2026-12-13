import { BusinessError } from '@kit.BasicServicesKit'
import access from '@ohos.bluetooth.access'
import bt from '@ohos.bluetooth.connection'
import spp from '@ohos.bluetooth.socket'
import { abilityAccessCtrl, common } from '@kit.AbilityKit'
import { BMW_ID85, Port, Stop, Observation } from '../connection/BMW'
import { router } from './Router'

export async function permission(ctx:common.UIAbilityContext):Promise<boolean> {
  const r=await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(ctx,['ohos.permission.ACCESS_BLUETOOTH'])
  return r.authResults[0]===0
}
export function radio():string {
  try {return access.getState()===access.BluetoothState.STATE_ON?'已开启':'未就绪'} catch {return '待授权'}
}
export class Devices {
  ids:string[]=[]
  names:string[]=[]
  private timer:number=-1
  private active:boolean=false
  private collect=(ids:string[]):void=>{
    for(const id of ids) {
      if(this.ids.includes(id) || this.ids.length>=40) continue
      this.ids.push(id)
      let name=''
      try {name=bt.getRemoteDeviceName(id)} catch {}
      this.names.push(name || '附近设备 '+this.ids.length)
    }
  }
  list(scan:boolean):void {
    this.stop()
    this.ids=[]
    this.names=[]
    this.collect(bt.getPairedDevices())
    if(scan) {
      bt.on('bluetoothDeviceFind',this.collect)
      this.active=true
      try {bt.startBluetoothDiscovery()} catch {this.stop();throw new Error('DISCOVERY')}
      this.timer=setTimeout(()=>this.stop(),10000)
    }
  }
  stop():void {
    clearTimeout(this.timer)
    if(!this.active) return
    this.active=false
    try {bt.off('bluetoothDeviceFind',this.collect)} catch {}
    try {bt.stopBluetoothDiscovery()} catch {}
  }
  async pair(id:string):Promise<void> {
    this.stop()
    if(!bt.getPairedDevices().includes(id)) await bt.pairDevice(id)
  }
}
export const devices=new Devices()

function numeric(err:BusinessError):number {
  return err && Number.isSafeInteger(err.code)?err.code:0
}
export class Probe implements Port {
  private target:string
  private peer:number=-1
  private emit:(s:string,detail?:Observation)=>void
  private poll:number=-1
  private closed:boolean=false
  private authorized:boolean
  private now:()=>number
  private releaseError:boolean=false
  private watching:boolean=false
  private pending:((s:string)=>void)|undefined=undefined
  private changed=(state:access.BluetoothState):void=>{
    if(state!==access.BluetoothState.STATE_ON && !this.closed) {
      this.trace('stateChange',this.now(),0,true,'UNKNOWN','BT_OFF')
      this.pending?.('BT_OFF')
    }
  }
  constructor(id:string,authorized:boolean,emit:(s:string,detail?:Observation)=>void,now:()=>number=()=>Date.now()) {
    this.target=id
    this.authorized=authorized
    this.emit=emit
    this.now=now
  }
  private trace(op:string,start:number,code:number=0,callback:boolean=false,peer:string='UNKNOWN',reason:string='OK'):string {
    const detail:Observation={operation:op,numeric_code:code,callback:callback,peer:peer,
      duration_ms:Math.max(0,this.now()-start),permission:this.authorized,retry:0}
    this.emit(reason,detail)
    return reason
  }
  private release(fd:number,server:boolean):boolean {
    const t=this.now()
    const op=server?'sppCloseServerSocket':'sppCloseClientSocket'
    try {
      if(server) spp.sppCloseServerSocket(fd)
      else spp.sppCloseClientSocket(fd)
    } catch(err) {
      this.releaseError=true
      this.trace(op,t,numeric(err as BusinessError),false,'UNKNOWN','BT_CLOSE')
      return false
    }
    this.trace(op,t)
    return true
  }
  private async observe():Promise<void> {
    try {
      const events=await router.refresh()
      if(!this.closed) events.forEach((s:string)=>this.emit(s))
    } catch {if(!this.closed) this.emit('NET_UNKNOWN')}
  }
  async execute(stage:string,signal:Stop):Promise<string> {
    const t=this.now()
    let op='getState'
    try {
      switch(stage) {
        case 'INIT':
          devices.stop()
          this.observe()
          this.poll=setInterval(()=>this.observe(),4000)
          return 'OK'
        case 'CAPABILITY':
          if(!this.authorized) return this.trace('requestPermissionsFromUser',t,0,false,'UNKNOWN','NO_PERMISSION')
          if(access.getState()!==access.BluetoothState.STATE_ON) return this.trace(op,t,0,false,'UNKNOWN','BT_OFF')
          this.trace(op,t)
          op='stateChange'
          access.on('stateChange',this.changed)
          this.watching=true
          return 'OK'
        case 'BT_PAIR':
          if(!this.target) return 'NO_TARGET'
          op='getPairedDevices'
          return this.trace(op,t,0,false,'UNKNOWN',bt.getPairedDevices().includes(this.target)?'OK':'UNPAIRED')
        case 'RFCOMM': return this.listen(signal)
        case 'AUTH':
          op='isConnected'
          if(this.peer<0 || !spp.isConnected(this.peer)) return this.trace(op,t,0,false,'UNKNOWN','BT_DISCONNECTED')
          this.trace(op,t)
          return 'AUTH_NOT_IMPLEMENTED'
        default: return 'UNSUPPORTED'
      }
    } catch(err) {return this.trace(op,t,numeric(err as BusinessError),false,'UNKNOWN','BT_QUERY')}
  }
  listen(signal:Stop,localOnly:boolean=false):Promise<string> {
    if(this.releaseError) return Promise.resolve('BT_CLOSE')
    if(this.pending || this.peer>=0 || this.closed) return Promise.resolve('BUSY')
    return new Promise<string>((resolve)=>{
      let server=-1
      let done=false
      let op='sppListen'
      let start=this.now()
      const finish=(reason:string):void=>{
        if(done) return
        done=true
        this.pending=undefined
        if(server>=0 && !this.release(server,true)) reason='BT_CLOSE'
        server=-1
        resolve(reason)
      }
      this.pending=finish
      signal.onStop(()=>{
        if(!done) this.trace(op,start,0,false,'UNKNOWN','CANCEL')
        finish('CANCEL')
      })
      if(done) return
      const uuid=localOnly?'a352fcd9-6700-4430-a978-3e59a0d48ebf':BMW_ID85.uuid
      try {
        spp.sppListen('HarmonyPlay Lab',{uuid:uuid,secure:true,type:spp.SppType.SPP_RFCOMM},(err,fd)=>{
          if(done) {if(!err) this.release(fd,true);return}
          if(err) {finish(this.trace(op,start,numeric(err),true,'UNKNOWN','BT_LISTEN'));return}
          server=fd
          this.trace(op,start,0,true)
          if(localOnly) {finish('OK');return}
          this.emit('WAIT_INVITE')
          op='sppAccept'
          start=this.now()
          try {
            spp.sppAccept(fd,(error,client)=>{
              if(done) {if(!error) this.release(client,false);return}
              if(error) {finish(this.trace(op,start,numeric(error),true,'UNKNOWN','BT_ACCEPT'));return}
              this.trace(op,start,0,true)
              const t=this.now()
              try {
                if(spp.getDeviceId(client)!==this.target) {
                  this.release(client,false)
                  finish(this.trace('getDeviceId',t,0,false,'MISMATCH','PEER_MISMATCH'))
                  return
                }
                this.peer=client
                finish(this.trace('getDeviceId',t,0,false,'MATCH'))
              } catch(e) {
                this.release(client,false)
                finish(this.trace('getDeviceId',t,numeric(e as BusinessError),false,'UNKNOWN','BT_PEER'))
              }
            })
          } catch(e) {finish(this.trace(op,start,numeric(e as BusinessError),false,'UNKNOWN','BT_ACCEPT'))}
        })
      } catch(e) {finish(this.trace(op,start,numeric(e as BusinessError),false,'UNKNOWN','BT_LISTEN'))}
    })
  }
  close():void {
    if(this.closed) return
    this.closed=true
    this.pending?.('CANCEL')
    clearInterval(this.poll)
    if(this.watching) {
      try {access.off('stateChange',this.changed)} catch {this.releaseError=true}
    }
    if(this.peer>=0) this.release(this.peer,false)
    this.peer=-1
    router.release()
    if(this.releaseError) throw new Error('BT_CLOSE')
  }
}
