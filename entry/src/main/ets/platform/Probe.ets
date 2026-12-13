import access from '@ohos.bluetooth.access'
import bt from '@ohos.bluetooth.connection'
import spp from '@ohos.bluetooth.socket'
import { abilityAccessCtrl, common } from '@kit.AbilityKit'
import { BMW_ID85, Port, Stop } from '../connection/BMW'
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

function closeServer(fd:number):void {
  try {spp.sppCloseServerSocket(fd)} catch {}
}
function closePeer(fd:number):void {
  try {spp.sppCloseClientSocket(fd)} catch {}
}
export class Probe implements Port {
  private target:string
  private peer:number=-1
  private emit:(s:string)=>void
  private poll:number=-1
  private closed:boolean=false
  private authorized:boolean
  constructor(id:string,authorized:boolean,emit:(s:string)=>void) {
    this.target=id
    this.authorized=authorized
    this.emit=emit
  }
  private async observe():Promise<void> {
    try {
      const events=await router.refresh()
      if(!this.closed) events.forEach((s:string)=>this.emit(s))
    } catch {if(!this.closed) this.emit('NET_UNKNOWN')}
  }
  async execute(stage:string,signal:Stop):Promise<string> {
    switch(stage) {
      case 'INIT':
        devices.stop()
        this.observe()
        this.poll=setInterval(()=>this.observe(),4000)
        return 'OK'
      case 'CAPABILITY':
        if(!this.authorized) return 'NO_PERMISSION'
        if(access.getState()!==access.BluetoothState.STATE_ON) return 'BT_OFF'
        this.emit('BT_READY')
        return 'OK'
      case 'BT_PAIR':
        if(!this.target) return 'NO_TARGET'
        return bt.getPairedDevices().includes(this.target)?'OK':'UNPAIRED'
      case 'RFCOMM': return this.listen(signal)
      case 'AUTH':
        if(this.peer<0 || !spp.isConnected(this.peer)) return 'BT_DISCONNECTED'
        return 'AUTH_UNAVAILABLE'
      default: return 'UNSUPPORTED'
    }
  }
  private listen(signal:Stop):Promise<string> {
    return new Promise<string>((resolve)=>{
      let server=-1
      signal.onStop(()=>{
        if(server>=0) closeServer(server)
        resolve('CANCEL')
      })
      spp.sppListen('HarmonyPlay Lab',{uuid:BMW_ID85.uuid,secure:true,type:spp.SppType.SPP_RFCOMM},(err,fd)=>{
        if(err) {resolve('BT_FAILED');return}
        if(signal.stopped) {closeServer(fd);return}
        server=fd
        this.emit('WAIT_INVITE')
        try {
          spp.sppAccept(fd,(error,client)=>{
            if(error) {resolve('BT_FAILED');return}
            if(signal.stopped) {closePeer(client);return}
            try {
              if(spp.getDeviceId(client)!==this.target) {closePeer(client);resolve('PEER_MISMATCH');return}
              this.peer=client
              resolve('OK')
            } catch { closePeer(client);resolve('BT_FAILED') }
          })
        } catch {resolve('BT_FAILED')}
      })
    })
  }
  close():void {
    this.closed=true
    clearInterval(this.poll)
    if(this.peer>=0) closePeer(this.peer)
    this.peer=-1
    router.release()
  }
}
