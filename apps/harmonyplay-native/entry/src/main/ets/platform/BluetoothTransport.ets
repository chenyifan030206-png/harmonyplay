import { BusinessError } from '@kit.BasicServicesKit'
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
  private firstRead?:ArrayBuffer
  private abortAdmission?:()=>void
  private pendingRead:boolean=false
  private rxCount:number=0
  private txCount:number=0
  private retries:number=0
  private highWater:number=0
  private lastTrace:number=0
  private lastTx:number=0
  report():void {
    journal.note('SPP_RX_BLOCKS',this.rxCount)
    journal.note('SPP_TX_FRAMES',this.txCount)
    journal.note('SPP_REPLAYS',this.retries)
    journal.note('SPP_QUEUE_PEAK',this.highWater)
    if (this.lastTrace) journal.note('LAST_AUTH_EVENT',this.lastTrace)
    if (this.lastTx) journal.note('LAST_TX_SIZE',this.lastTx)
  }
  private listener:number = -1
  private fd:number = -1
  private cancelled:boolean = false
  private generation:number
  constructor(generation:number) { this.generation=generation }
  close():void {
    this.report()
    this.cancelled=true
    this.abortAdmission?.()
    this.firstRead=undefined
    this.receiving=false
    this.wake?.()
    this.inbox=[]
    this.queuedBytes=0
    if (this.fd >= 0) closeClient(this.fd)
    if (this.listener >= 0) closeServer(this.listener)
    this.listener=-1
    this.fd=-1
    try { end(this.generation) } catch { journal.note('LINK_RELEASE_FAILED') }
  }
  async accept(target:string,id9:boolean):Promise<void> {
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
    if (this.cancelled) throw new Error('CANCELLED')
    // One owner. Retain the listener until teardown. No iAP state or
    // authorization can migrate between short-lived RFCOMM connections.
    await new Promise<void>((resolve,reject) => {
      let done=false
      let failures=0
      let dialTimer=-1
      let readTimer=-1
      let dialed=false
      let accepting=false
      const finish=(error?:Error):void=>{
        if(done) return
        done=true
        clearTimeout(dialTimer)
        clearTimeout(readTimer)
        this.abortAdmission=undefined
        if(error) reject(error)
        else resolve()
      }
      this.abortAdmission=()=>finish(new Error('CANCELLED'))
      const listen=():void=>{
        if(done || accepting || this.fd>=0) return
        accepting=true
        try {
          socket.sppAccept(this.listener,(err,fd)=>{
            accepting=false
            if(err) {
              if(!done && this.fd<0) finish(err)
              return
            }
            admit(fd,false)
          })
        } catch(e) { finish(e as Error) }
      }
      const scheduleDial=(delay:number):void=>{
        if(!id9 || dialed || done) return
        clearTimeout(dialTimer)
        dialTimer=setTimeout(()=>{
          if(done || this.cancelled || this.fd>=0 || dialed) return
          dialed=true
          try {
            if(!bt.getPairedDevices().includes(target)) {finish(new Error('UNPAIRED'));return}
            journal.note('SPP_OUTBOUND_CALL')
            const client:socket.SppOptions={
              uuid:'00000000-deca-fade-deca-deafdecacaff',secure:true,type:socket.SppType.SPP_RFCOMM
            }
            socket.sppConnect(target,client,(err,fd)=>{
              if(err) {
                if(!done) journal.note('SPP_OUTBOUND_FAILED',err.code)
                return
              }
              admit(fd,true)
            })
          } catch(e) { if(!done) journal.note('SPP_OUTBOUND_FAILED',(e as BusinessError).code ?? 0) }
        },delay)
      }
      const admit=(id:number,outbound:boolean):void=>{
        if(done || this.cancelled || this.fd>=0) {
          if(id!==this.fd) closeClient(id)
          return
        }
        try {
          if(socket.getDeviceId(id)!==target || !bt.getPairedDevices().includes(target)) {
            closeClient(id)
            journal.note('BT_PEER_REJECTED')
            listen()
            return
          }
          this.fd=id
          journal.note(outbound?'SPP_OUTBOUND_MATCHED':'SPP_PEER_MATCHED')
          journal.note('BT_ACCEPTED')
          readTimer=setTimeout(()=>{
            if(!done && this.fd===id) finish(new Error('IAP2_TIMEOUT'))
          },15000)
          this.readFrame().then((data:ArrayBuffer)=>{
            if(done || this.cancelled) return
            if(!bt.getPairedDevices().includes(target)) {finish(new Error('UNPAIRED'));return}
            if(socket.getDeviceId(id)!==target) {finish(new Error('BT_DENIED'));return}
            this.firstRead=data
            this.operation='BT_ACCEPT_DISPATCH_FAILED'
            finish()
          }).catch((error:Error)=>{
            if(done || this.cancelled) return
            clearTimeout(readTimer)
            const code=(error as BusinessError)?.code ?? 0
            journal.note('SPP_FIRST_READ_ERROR',code)
            try { journal.note('SPP_CONNECTED_AT_ERROR',socket.isConnected(id)?1:0) }
            catch { journal.note('SPP_STATE_UNAVAILABLE') }
            closeClient(id)
            this.fd=-1
            if((code!==2901054 && error?.message!=='BT_EOF') || ++failures>=3) {
              finish(error || new Error('SPP_READ_FAILED'))
              return
            }
            journal.note('SPP_REACCEPT',failures)
            listen()
            scheduleDial(1000)
          })
        } catch(e) {
          if(this.fd!==id) closeClient(id)
          finish(e as Error)
        }
      }
      listen()
      scheduleDial(8000)
    })
  }
  private async readFrame():Promise<ArrayBuffer> {
    if (this.cancelled) throw new Error('CANCELLED')
    this.operation='SPP_READ_FAILED'
    const first=this.rxCount===0
    const reading=socket.sppReadAsync(this.fd)
    if(first) journal.note('SPP_FIRST_READ_CALL')
    const data=await reading
    if (this.cancelled) throw new Error('CANCELLED')
    if (!data || data.byteLength===0) throw new Error('BT_EOF')
    this.rxCount++
    if(first) journal.note('SPP_FIRST_READ_DONE',data.byteLength)
    return data
  }
  private async receiveLoop():Promise<void> {
    try {
      while (this.receiving && !this.cancelled) {
        const bytes=await socket.sppReadAsync(this.fd)
        if (!this.receiving || this.cancelled) return
        if (!bytes || !bytes.byteLength) throw new Error('BT_EOF')
        if (this.inbox.length>=256 || this.queuedBytes+bytes.byteLength>131072) throw new Error('SPP_OVERFLOW')
        this.rxCount++
        this.highWater=Math.max(this.highWater,this.queuedBytes+bytes.byteLength)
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
  // A timer wakes the native SYN scheduler without launching another read.
  private async linkInput():Promise<ArrayBuffer> {
    if (!this.pendingRead && !this.inbox.length && !this.readError) {
      this.pendingRead=true
      this.readFrame().then((bytes:ArrayBuffer)=>{
        if(this.cancelled) return
        this.pendingRead=false
        this.inbox.push(bytes)
        this.queuedBytes+=bytes.byteLength
        this.wake?.()
      }).catch((err:Error)=>{
        if(this.cancelled) return
        this.pendingRead=false
        this.readError=err || new Error('SPP_READ_FAILED')
        this.wake?.()
      })
    }
    return this.nextInput()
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
    this.lastTx=result.length-1
    await socket.sppWriteAsync(this.fd,result.buffer.slice(1) as ArrayBuffer)
    this.txCount++
    if (this.cancelled) throw new Error('CANCELLED')
    this.operation='IAP2_WRITE_DONE_FAILED'
  }
  async authorize(target:string,profile:string,local:string,dir:string):Promise<void> {
    this.operation='ACCESSORY_START_FAILED'
    if (this.cancelled || !authStart(this.generation,target,profile,local,dir)) throw new Error('ACCESSORY_START_FAILED')
    this.receiving=true
    this.receiveLoop()
    await this.exchange()
  }
  async maintain():Promise<void> {
    await this.exchange()
    throw new Error('INVALID_HANDOFF')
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
      if(result[0]>=5 && result[0]<=32) {
        this.lastTrace=result[0]
        if(this.lastTrace>=8 && this.lastTrace<=10) this.retries++
        journal.note(linkEvent(this.lastTrace))
        continue
      }
      if(result[0]===3) {
        this.operation='HANDOFF_FAILED'
        return
      }
      if(result[0]===0) await new Promise<void>(resolve=>setTimeout(resolve,5))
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
    journal.note('IAP2_BEGIN_CALL')
    if (!begin(this.generation)) throw new Error('LINK_BUSY')
    journal.note('IAP2_LINK_STARTED')
    let first=true
    while (!this.cancelled) {
      this.operation='SPP_READ_FAILED'
      let input=first && this.firstRead ? this.firstRead : await this.linkInput()
      this.firstRead=undefined
      if (this.cancelled) throw new Error('CANCELLED')
      if (this.readError) throw this.readError
      this.operation='IAP2_INGEST_FAILED'
      if (first) {
        journal.note('SPP_FIRST_RX',input.byteLength)
        journal.note('IAP2_FIRST_INGEST_CALL')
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
        if (result[0]===4) {
          this.retries++
          journal.note('SYN_REPLAY',this.retries)
        }
        if (result[0] !== 1 && result[0] !== 2 && result[0] !== 4) throw new Error('IAP2_INVALID_FRAME')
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

export function linkEvent(code:number):string {
  const names=['IAP2_RESTART','WIFI_CONFIG_REPROBE','AVAILABILITY_REPROBE','SYN_REPLAY',
          'DATA_REPLAY','GAP_REPLAY','IDENTIFICATION_RX','IDENTIFICATION_UPDATE','CERT_VERIFIED',
          'CHALLENGE_VERIFIED','WIFI_5703_RX','SESSION_4301_RX','HUKS_OPEN','HUKS_READY','LEGACY_DISCOVERY','BT_MAINTAIN',
          'IDENTIFICATION_REQUEST_TX','CERT_REQUEST_TX','CHALLENGE_TX','PROOF_ACCEPT_TX','CONTROL_V1','CONTROL_IDENT_FIRST',
          'EA_CONFIRMED','EA_DECLINED','PLAYBACK_SUBSCRIBED','PLAYBACK_UNSUBSCRIBED','HUD_SUBSCRIBED','HUD_UNSUBSCRIBED']
  return names[code-5] ?? 'UNKNOWN_LINK_EVENT'
}
