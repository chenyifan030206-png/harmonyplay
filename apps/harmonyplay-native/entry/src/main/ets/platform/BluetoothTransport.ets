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
  // Only fixed operation names may reach the diagnostic journal.
  private operation:string='SYSTEM_ERROR'
  failureStage():string { return this.operation }
  handoffTaken():void { this.operation='WIFI_JOIN_FAILED' }
  // Exactly one outstanding sppReadAsync per accepted socket. During proof
  // processing the worker may spend time in HUKS or certificate validation.
  private inbox:ArrayBuffer[]=[]
  private queuedBytes:number=0
  private readError?:Error
  private wake?:()=>void
  private receiving:boolean=false
  private firstRead?:Promise<ArrayBuffer>
  private listener:number = -1
  private fd:number = -1
  private cancelled:boolean = false
  private generation:number
  constructor(generation:number) { this.generation=generation }
  close():void {
    this.cancelled=true
    this.firstRead=undefined
    this.receiving=false
    this.wake?.()
    this.inbox=[]
    this.queuedBytes=0
    if (this.listener >= 0) closeServer(this.listener)
    if (this.fd >= 0) closeClient(this.fd)
    this.listener=-1
    this.fd=-1
    try { end(this.generation) } catch { journal.note('LINK_RELEASE_FAILED') }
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
        // Arm the first read before listener cleanup, disk journal and UI work.
        // Consume a rejection locally until handshake() awaits this same promise.
        this.firstRead=this.readFrame().catch((err:Error)=>{
          this.readError=err || new Error('SPP_READ_FAILED')
          return new ArrayBuffer(0)
        })
        this.operation='BT_ACCEPT_DISPATCH_FAILED'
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
  private async readFrame():Promise<ArrayBuffer> {
    if (this.cancelled) throw new Error('CANCELLED')
    this.operation='SPP_READ_FAILED'
    const data=await socket.sppReadAsync(this.fd)
    if (this.cancelled) throw new Error('CANCELLED')
    if (data.byteLength===0) throw new Error('BT_EOF')
    return data
  }
  private async receiveLoop():Promise<void> {
    try {
      while (this.receiving && !this.cancelled) {
        const bytes=await socket.sppReadAsync(this.fd)
        if (!this.receiving || this.cancelled) return
        if (!bytes || !bytes.byteLength) throw new Error('BT_EOF')
        if (this.inbox.length>=256 || this.queuedBytes+bytes.byteLength>131072) throw new Error('SPP_OVERFLOW')
        this.inbox.push(bytes)
        this.queuedBytes+=bytes.byteLength
        this.wake?.()
      }
    } catch(e) {
      if (!this.receiving || this.cancelled) return
      this.readError=(e as Error) || new Error('SPP_READ_FAILED')
      this.wake?.()
    }
  }
  private async nextInput():Promise<ArrayBuffer> {
    this.operation='SPP_READ_FAILED'
    if (!this.inbox.length && !this.readError && !this.cancelled) {
      await new Promise<void>(resolve=>{
        const timer=setTimeout(()=>{this.wake=undefined;resolve()},100)
        this.wake=()=>{clearTimeout(timer);this.wake=undefined;resolve()}
      })
    }
    if (this.cancelled) throw new Error('CANCELLED')
    if (this.readError) throw this.readError
    // Empty means an idle clock tick only. Actual zero-byte reads are EOF.
    const data=this.inbox.shift() ?? new ArrayBuffer(0)
    this.queuedBytes-=data.byteLength
    return data
  }
  private async writeFrame(result:Uint8Array):Promise<void> {
    if (this.cancelled) throw new Error('CANCELLED')
    // This listener only accepts SPP_RFCOMM. Its SDK transmit limit is zero
    // (unlimited). Send one bounded native reply, excluding the bridge tag.
    if (result.length<=1 || result.length>65536) throw new Error('IAP2_INVALID_FRAME')
    this.operation='SPP_WRITE_FAILED'
    await socket.sppWriteAsync(this.fd,result.buffer.slice(1) as ArrayBuffer)
    if (this.cancelled) throw new Error('CANCELLED')
    this.operation='IAP2_WRITE_DONE_FAILED'
  }
  async authorize(target:string,profile:string,local:string,code:string,dir:string):Promise<void> {
    this.operation='ACCESSORY_START_FAILED'
    if (this.cancelled || !authStart(this.generation,target,profile,local,code,dir)) throw new Error('ACCESSORY_START_FAILED')
    this.receiving=true
    this.receiveLoop()
    try {
      await this.exchange()
    } finally {
      this.receiving=false
      this.inbox=[]
      this.queuedBytes=0
    }
  }
  private async exchange():Promise<void> {
    let input=new ArrayBuffer(0)
    while(!this.cancelled) {
      if (this.readError) {
        this.operation='SPP_READ_FAILED'
        throw this.readError
      }
      this.operation='ACCESSORY_STEP_FAILED'
      const result=new Uint8Array(authStep(this.generation,input))
      input=new ArrayBuffer(0)
      if(result[0]===3) {
        this.operation='HANDOFF_FAILED'
        return
      }
      if(result[0]===0) await new Promise<void>(resolve=>setTimeout(resolve,15))
      else if(result[0]===1) {
        input=await this.nextInput()
      } else if(result[0]===2) await this.writeFrame(result)
      else throw new Error('IAP2_INVALID_FRAME')
    }
    throw new Error('CANCELLED')
  }
  async handshake():Promise<void> {
    if (this.cancelled) throw new Error('CANCELLED')
    this.operation='IAP2_BEGIN_FAILED'
    if (!begin(this.generation)) throw new Error('LINK_BUSY')
    journal.note('IAP2_LINK_STARTED')
    let first=true
    while (!this.cancelled) {
      this.operation='SPP_READ_FAILED'
      let input=first && this.firstRead ? await this.firstRead : await this.readFrame()
      this.firstRead=undefined
      if (this.cancelled) throw new Error('CANCELLED')
      if (this.readError) throw this.readError
      this.operation='IAP2_INGEST_FAILED'
      if (first) {
        journal.note('SPP_FIRST_RX')
        first=false
      }
      while (!this.cancelled) {
        this.operation='IAP2_INGEST_FAILED'
        const result = new Uint8Array(ingest(this.generation,input))
        this.operation='IAP2_DISPATCH_FAILED'
        if (result[0] === 0) break
        if (result[0] === 3) {
          this.operation='ACCESSORY_START_FAILED'
          return
        }
        if (result[0] !== 1 && result[0] !== 2) throw new Error('IAP2_INVALID_FRAME')
        journal.note(result[0]===1?'DETECT_ECHO_PENDING':'SYN_ACK_PENDING')
        await this.writeFrame(result)
        if (this.cancelled) break
        journal.note(result[0] === 1 ? 'DETECT_ECHO_WRITTEN' : 'SYN_ACK_WRITTEN')
        input=new ArrayBuffer(0)
      }
    }
    throw new Error('CANCELLED')
  }
}
