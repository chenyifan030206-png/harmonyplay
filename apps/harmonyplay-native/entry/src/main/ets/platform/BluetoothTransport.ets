import bt from '@ohos.bluetooth.connection'
import socket from '@ohos.bluetooth.socket'
import access from '@ohos.bluetooth.access'
import wifi from '@ohos.wifiManager'
import { abilityAccessCtrl, common } from '@kit.AbilityKit'
import { begin, end, ingest, authStart, authStep } from 'libharmonyplay.so'
import { journal } from '../diagnostics/GateLog'

export class Car {
  id: string
  name: string
  constructor(id:string, name:string) { this.id=id; this.name=name }
}
export async function paired(context:common.UIAbilityContext): Promise<Car[]> {
  const grant = await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(context,
    ['ohos.permission.ACCESS_BLUETOOTH'])
  if (grant.authResults[0] !== 0) throw new Error('BT_DENIED')
  journal.note('BT_PERMISSION_GRANTED')
  if (access.getState() !== access.BluetoothState.STATE_ON) throw new Error('BT_OFF')
  return bt.getPairedDevices().map((id:string,i:number) => {
    let name = ''
    try { name = bt.getRemoteDeviceName(id) } catch {}
    return new Car(id,(name || '已配对设备')+' · '+(i+1))
  })
}

function closeClient(id:number):void {
  try { socket.sppCloseClientSocket(id) } catch { journal.note('BT_CLOSE_FAILED') }
}
function closeServer(id:number):void {
  try { socket.sppCloseServerSocket(id) } catch { journal.note('LISTENER_CLOSE_FAILED') }
}

export class BluetoothTransport {
  private listener:number = -1
  private fd:number = -1
  private cancelled:boolean = false
  private generation:number
  constructor(generation:number) { this.generation=generation }
  close():void {
    this.cancelled=true
    if (this.listener >= 0) closeServer(this.listener)
    if (this.fd >= 0) closeClient(this.fd)
    this.listener=-1
    this.fd=-1
    end(this.generation)
  }
  async accept(target:string):Promise<void> {
    if (this.cancelled) throw new Error('CANCELLED')
    if (!wifi.isWifiActive()) throw new Error('WIFI_OFF')
    journal.note('WIFI_ENABLED')
    const options:socket.SppOptions = {
      uuid:'00000000-deca-fade-deca-deafdecacafe', secure:true, type:socket.SppType.SPP_RFCOMM
    }
    await new Promise<void>((resolve,reject) => {
      socket.sppListen('HarmonyPlay',options,(err,id) => {
        if (err) { reject(err); return }
        if (this.cancelled) { closeServer(id); reject(new Error('CANCELLED')); return }
        this.listener=id
        resolve()
      })
    })
    if (!this.cancelled) journal.note('SPP_LISTENING')
    while (!this.cancelled) {
      const id=await new Promise<number>((resolve,reject) => {
        socket.sppAccept(this.listener,(err,fd) => {
          if (err) { reject(err); return }
          if (this.cancelled) { closeClient(fd); reject(new Error('CANCELLED')); return }
          resolve(fd)
        })
      })
      if (this.cancelled) { closeClient(id); break }
      this.fd=id
      if (socket.getDeviceId(id) === target && bt.getPairedDevices().includes(target) && socket.isConnected(id)) {
        closeServer(this.listener)
        this.listener=-1
        return
      }
      closeClient(id)
      this.fd=-1
      journal.note('BT_PEER_REJECTED')
    }
    throw new Error('CANCELLED')
  }
  private async writeFrame(result:Uint8Array):Promise<void> {
    const max=socket.getMaxTransmitDataSize(this.fd)
    if(max<=0 || result.length<=1) throw new Error('IAP2_INVALID_FRAME')
    for(let offset=1;offset<result.length;offset+=max) {
      if(this.cancelled) throw new Error('CANCELLED')
      await socket.sppWriteAsync(this.fd,result.slice(offset,offset+max).buffer as ArrayBuffer)
    }
  }
  async authorize(target:string,profile:string,local:string,code:string,dir:string):Promise<void> {
    if (this.cancelled || !authStart(this.generation,target,profile,local,code,dir)) throw new Error('ACCESSORY_START_FAILED')
    let input=new ArrayBuffer(0)
    while(!this.cancelled) {
      const result=new Uint8Array(authStep(this.generation,input))
      input=new ArrayBuffer(0)
      if(result[0]===3) return
      if(result[0]===0) await new Promise<void>(resolve=>setTimeout(resolve,15))
      else if(result[0]===1) {
        input=await socket.sppReadAsync(this.fd)
        if (!input.byteLength) throw new Error('BT_EOF')
      } else if(result[0]===2) await this.writeFrame(result)
      else throw new Error('IAP2_INVALID_FRAME')
    }
    throw new Error('CANCELLED')
  }
  async handshake():Promise<void> {
    if (this.cancelled || !begin(this.generation)) throw new Error('LINK_BUSY')
    while (!this.cancelled) {
      let input = await socket.sppReadAsync(this.fd)
      if (input.byteLength === 0) throw new Error('BT_EOF')
      while (!this.cancelled) {
        const result = new Uint8Array(ingest(this.generation,input))
        if (result[0] === 0) break
        if (result[0] === 3) return
        if (result[0] !== 1 && result[0] !== 2) throw new Error('IAP2_INVALID_FRAME')
        await this.writeFrame(result)
        if (this.cancelled) break
        journal.note(result[0] === 1 ? 'DETECT_ECHO_WRITTEN' : 'SYN_ACK_WRITTEN')
        input=new ArrayBuffer(0)
      }
    }
    throw new Error('CANCELLED')
  }
}
