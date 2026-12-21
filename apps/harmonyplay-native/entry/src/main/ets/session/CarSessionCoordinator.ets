import { common } from '@kit.AbilityKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { BluetoothTransport, Car, paired } from '../platform/BluetoothTransport'
import { network } from '../platform/WifiLeaseManager'
import { journal } from '../diagnostics/GateLog'

export function errorCode(e:Error):number {
  const code=(e as BusinessError).code
  return Number.isSafeInteger(code) ? code : 0
}
export function describe(e:Error):string {
  switch (e.message) {
    case 'BT_DENIED': return '请在系统设置中允许访问蓝牙'
    case 'BT_OFF': return '请在系统设置中打开经典蓝牙'
    case 'WIFI_OFF': return '请在系统设置中打开 WLAN'
    case 'UNPAIRED': return '请先在系统蓝牙设置中配对并重新选择车机'
    case 'BT_EOF': return '车机已关闭蓝牙链路'
    case 'IAP2_INVALID_FRAME': return '车机帧校验或协商失败'
    case 'BLOCKED_AUTH_PROVIDER': return '链路已协商，缺少授权的原生会话组件，已断开'
    default: return '系统操作失败，错误码 '+errorCode(e)
  }
}
type Render = (stage:string, detail:string, active:boolean) => void
class CarSessionCoordinator {
  private gen:number=0
  private current?: BluetoothTransport
  private timer:number=-1
  private render?: Render
  attach(render:Render):void { this.render=render }
  detach():void { this.stop(); this.render=undefined }
  connect(ctx:common.UIAbilityContext, car:Car, profile:string):string {
    this.stop()
    const g=++this.gen
    const id=journal.begin(g)
    const transport=new BluetoothTransport(g)
    this.current=transport
    this.render?.('PERMISSION_CHECK','正在核对配对与系统权限',true)
    this.run(ctx,car,profile,transport).catch((e:Error) => {
      if (this.current !== transport) return
      const known=['BT_DENIED','BT_OFF','WIFI_OFF','UNPAIRED','BT_EOF','IAP2_INVALID_FRAME','BLOCKED_AUTH_PROVIDER']
      this.fail(known.includes(e.message)?e.message:'SYSTEM_ERROR',describe(e),errorCode(e))
    })
    return id
  }
  private deadline(t:BluetoothTransport,ms:number,code:string):void {
    clearTimeout(this.timer)
    this.timer=setTimeout(() => {
      if (this.current===t) this.fail(code,'等待车机超时，已关闭本轮连接',0)
    },ms)
  }
  private async run(ctx:common.UIAbilityContext,car:Car,profile:string,t:BluetoothTransport):Promise<void> {
    const cars=await paired(ctx)
    if (t!==this.current) return
    if (!cars.some((item:Car) => item.id===car.id)) throw new Error('UNPAIRED')
    journal.note(profile==='IDC23'?'PROFILE_IDC23':'PROFILE_MGU')
    journal.note('WAIT_PAIRED_CAR')
    this.render?.('WAIT_PAIRED_CAR','请在已选车机上发起连接',true)
    this.deadline(t,60000,'BT_TIMEOUT')
    await t.accept(car.id)
    if (t!==this.current) return
    journal.note('BT_ACCEPTED')
    this.render?.('BT_ACCEPTED','蓝牙已接入，等待车机链路协商',true)
    this.deadline(t,15000,'IAP2_TIMEOUT')
    await t.handshake()
    if (t!==this.current) return
    journal.note('IAP2_LINK_ACK')
    // No approved identity/verification provider is linked. No identification, credentials or media.
    throw new Error('BLOCKED_AUTH_PROVIDER')
  }
  private cleanup():void {
    clearTimeout(this.timer)
    network.invalidate()
    this.current?.close()
    this.current=undefined
    journal.finish()
  }
  private fail(stage:string,message:string,code:number):void {
    journal.note(stage,code)
    this.cleanup()
    this.render?.(stage,message,false)
  }
  stop():void {
    if (!this.current) return
    journal.note('DISCONNECTING')
    this.cleanup()
    this.render?.('IDLE','已断开',false)
  }
}
export const session = new CarSessionCoordinator()
