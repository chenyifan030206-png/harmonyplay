// MGU waits for an inbound invitation. No outbound probing or profile disconnect.
export const BMW_ID85 = {
  uuid:'00000000-deca-fade-deca-deafdecacafe',
  stages:['INIT','CAPABILITY','BT_PAIR','RFCOMM','AUTH','WIFI_HANDOFF','REACHABILITY',
    'DISCOVERY','SESSION','VIDEO','AUDIO','PROJECTION','DISCONNECT']
}
export const stages:string[] = BMW_ID85.stages
export const checks:string[]=['T01','T02','T03','T04','T05','T06','T07','T08','T09','T10']
export const operations:string[]=['getState','getPairedDevices','sppListen','sppAccept','getDeviceId',
  'isConnected','sppCloseClientSocket','sppCloseServerSocket','stateChange','requestPermissionsFromUser']
export interface Observation {
  operation:string
  numeric_code:number
  callback:boolean
  peer:string
  duration_ms:number
  permission:boolean
  retry:number
}
export const errors:string[] = ['OK','BEGIN','BUSY','DEADLINE','CANCEL','BACKGROUND','APP_EXIT',
  'NOT_SELECTED','AWAIT_CONFIRM','CHECK_ERROR','NET_OFFLINE','NO_CREDENTIAL','BT_LISTEN','BT_ACCEPT','BT_PEER','BT_QUERY','BT_CLOSE','BT_OFF','NO_PERMISSION','NO_TARGET','UNPAIRED','BT_FAILED','BT_DISCONNECTED','PEER_MISMATCH',
  'WIFI_DISCONNECTED','AUTH_FAILED','AUTH_TIMEOUT','AUTH_NOT_IMPLEMENTED','AUTH_DEPENDENCY_UNAVAILABLE','AUTH_UNAVAILABLE','PROTOCOL_END','UNSUPPORTED',
  'SYSTEM_RECLAIM','USER_STOP','CRASH','INTERRUPTED','PLATFORM','RETRY','NOT_RUN','CLOSED',
  'NET_CHANGED','BT_READY','WIFI_ON','WIFI_OFF','CELL','WLAN','VALIDATED','NET_UNKNOWN','WAIT_INVITE']
export const outcomes:string[] = ['NOT_RUN','RUNNING','PASS','FAIL','TIMEOUT','SKIPPED','UNAVAILABLE','CANCELLED']
export class Step {
  stage:string
  result:string='NOT_RUN'
  error_code:string='NOT_RUN'
  start:string=''
  end:string=''
  duration_ms:number=0
  attempt:number=0
  constructor(stage:string) { this.stage=stage }
}
export interface Port {
  execute(stage:string, signal:Stop):Promise<string>
  close():void
}
export class Stop {
  stopped:boolean=false
  private actions:Array<()=>void>=[]
  onStop(fn:()=>void):void {
    if (this.stopped) fn()
    else this.actions.push(fn)
  }
  close():void {
    this.stopped=true
    for(const fn of this.actions.splice(0)) {
      try { fn() } catch {}
    }
  }
}
export function resultFor(code:string):string {
  if(code==='OK') return 'PASS'
  if(['NOT_SELECTED','AWAIT_CONFIRM'].includes(code)) return 'SKIPPED'
  if(code==='DEADLINE' || code==='AUTH_TIMEOUT') return 'TIMEOUT'
  if(['CANCEL','BACKGROUND','APP_EXIT'].includes(code)) return 'CANCELLED'
  if(['AUTH_NOT_IMPLEMENTED','AUTH_DEPENDENCY_UNAVAILABLE','AUTH_UNAVAILABLE','UNSUPPORTED'].includes(code)) return 'UNAVAILABLE'
  return 'FAIL'
}
export function exitCode(reason:number):string {
  if(reason===3 || reason===4) return 'CRASH'
  if(reason===6 || reason===7) return 'SYSTEM_RECLAIM'
  if(reason===9) return 'USER_STOP'
  return 'INTERRUPTED'
}
