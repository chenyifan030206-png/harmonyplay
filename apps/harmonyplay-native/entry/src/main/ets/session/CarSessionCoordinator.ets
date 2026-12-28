import { credentials, runSession, pollSession } from 'libharmonyplay.so'
import { localMedia } from '../media/LocalMedia'
import { common } from '@kit.AbilityKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { BluetoothTransport, Car, paired, linkEvent } from '../platform/BluetoothTransport'
import { network } from '../platform/WifiLeaseManager'
import { journal } from '../diagnostics/GateLog'

export function errorCode(e:Error):number {
  if (!e) return 0
  const code=(e as BusinessError).code
  return Number.isSafeInteger(code) ? code : 0
}
export function describe(e:Error):string {
  switch (e.message) {
    case 'NETWORK_CHANGED': return '车机网络已变化，本次投送已停止'
    case 'NO_SAME_LINK_ROUTE': return '无法确认本次车机 WLAN 及直连路由'
    case 'WIFI_AMBIGUOUS': return '有多个 WLAN，无法确认车机网络'
    case 'CANDIDATE_DENIED': return '系统没有批准加入车机 WLAN'
    case 'INVALID_HANDOFF': return '未取得有效的本轮交接信息'
    case 'RUNTIME_BUSY': return '会话已失效或上一轮仍在清理'
    case 'BT_DENIED': return '请在系统设置中允许访问蓝牙'
    case 'BT_OFF': return '请在系统设置中打开经典蓝牙'
    case 'WIFI_OFF': return '请在系统设置中打开 WLAN'
    case 'UNPAIRED': return '请先在系统蓝牙设置中配对并重新选择车机'
    case 'LINK_BUSY': return '上一轮蓝牙链路尚未释放'
    case 'IAP2_BEGIN_FAILED': return '无法启动原生蓝牙握手'
    case 'IAP2_INGEST_FAILED': return '原生蓝牙帧处理失败'
    case 'IAP2_TIMEOUT': return '蓝牙已接入，但未收到车机首包'
    case 'SPP_READ_FAILED': return '读取车机蓝牙数据失败'
    case 'SPP_WRITE_FAILED': return '发送蓝牙应答失败'
    case 'SPP_OVERFLOW': return '蓝牙接收队列超限，已断开'
    case 'BT_ACCEPT_DISPATCH_FAILED': return '车机已接入，启动握手前发生错误'
    case 'IAP2_DISPATCH_FAILED': return '蓝牙帧分发失败'
    case 'IAP2_WRITE_DONE_FAILED': return '蓝牙应答完成处理失败'
    case 'ACCESSORY_STEP_FAILED': return '附件认证交互失败'
    case 'HANDOFF_FAILED': return '读取已验证的热点信息失败'
    case 'WIFI_JOIN_FAILED': return '加入车机网络失败'
    case 'IAP2_BAD_SYN': return '车机的链路协商参数不兼容'
    case 'IAP2_BAD_ACK': return '车机确认帧与本轮握手不一致'
    case 'IAP2_LINK_LOST': return '蓝牙握手已失效'
    case 'IAP2_IDENTIFICATION': return '附件识别信息无效或被拒绝'
    case 'IAP2_SEQUENCE': return '附件帧序号或通道不匹配'
    case 'IAP2_ENDPOINT': return '车机会话端点缺失或冲突'
    case 'IAP2_PROOF_ORDER': return '附件认证消息顺序错误或车机拒绝'
    case 'IAP2_EARLY_ACK': return '车机在协商应答写完前发来确认'
    case 'IAP2_PREFIX': return '车机首帧标志不匹配'
    case 'IAP2_HEADER': return '蓝牙帧头长度或校验不匹配'
    case 'IAP2_PAYLOAD': return '蓝牙帧载荷校验失败'
    case 'IAP2_RETRY_LIMIT': return '蓝牙重传次数已用尽'
    case 'IAP2_RESTART_LIMIT': return '车机反复重启协商，本次连接已停止'
    case 'IAP2_PEER_RESET': return '车机重置了蓝牙连接'
    case 'IAP2_TRANSPORT_CHANGED': return '车机重新协商，请重新连接'
    case 'IAP2_IO_TIMEOUT': return '等待附件响应超时'
    case 'BT_EOF': return '车机已关闭蓝牙链路'
    case 'HUKS_FAILED': return '控制器密钥不可用，请核对设备密钥服务与本机绑定'
    case 'CERT_REJECTED': return '附件证书链或证书策略校验失败'
    case 'CHALLENGE_REJECTED': return '附件挑战超时或签名无效'
    case 'PIN_MISMATCH': return '本车身份与已保存绑定不一致，已停止'
    case 'WIFI_UNSUPPORTED': return '车机热点安全类型或参数不受支持'
    case 'IDENTITY_REQUIRED': return '需要本机真实蓝牙地址'
    case 'ACCESSORY_REJECTED': return '附件验证或本轮交接失败，已断开'
    case 'IAP2_INVALID_FRAME': return '车机帧校验或协商失败'
    case 'ACCESSORY_START_FAILED': return '未能启动本轮附件认证任务，已断开'
    default: return '系统操作失败，错误码 '+errorCode(e)
  }
}
type Render = (stage:string, detail:string, active:boolean) => void
class CarSessionCoordinator {
  private poll:number=-1
  private gen:number=0
  private current?: BluetoothTransport
  private timer:number=-1
  private render?: Render
  attach(render:Render):void { this.render=render }
  detach():void { this.stop(); this.render=undefined }
  connect(ctx:common.UIAbilityContext, car:Car, profile:string, mode:number,local:string):string {
    this.stop()
    const g=++this.gen
    const id=journal.begin(g)
    const transport=new BluetoothTransport(g)
    this.current=transport
    this.render?.('PERMISSION_CHECK','正在核对配对与系统权限',true)
    this.run(ctx,car,profile,transport,g,mode,local).catch((e:Error) => this.rejected(transport,e,false))
    return id
  }
  private rejected(transport:BluetoothTransport,e:Error,maintenance:boolean):void {
      if (this.current !== transport) return
      const known=['IAP2_TIMEOUT','IAP2_EARLY_ACK','IAP2_PREFIX','IAP2_HEADER','IAP2_PAYLOAD','IAP2_RETRY_LIMIT','IAP2_RESTART_LIMIT','IAP2_PEER_RESET','IAP2_TRANSPORT_CHANGED','IAP2_IO_TIMEOUT','SPP_OVERFLOW','IAP2_BAD_SYN','IAP2_BAD_ACK','IAP2_LINK_LOST','IAP2_IDENTIFICATION','IAP2_SEQUENCE','IAP2_ENDPOINT','IAP2_PROOF_ORDER','LINK_BUSY','BT_DENIED','BT_OFF','WIFI_OFF','UNPAIRED','BT_EOF','IAP2_INVALID_FRAME','ACCESSORY_START_FAILED','NETWORK_CHANGED','NO_SAME_LINK_ROUTE','CANDIDATE_DENIED','WIFI_AMBIGUOUS','INVALID_HANDOFF','RUNTIME_BUSY','ACCESSORY_REJECTED','HUKS_FAILED','CERT_REJECTED','CHALLENGE_REJECTED','PIN_MISMATCH','WIFI_UNSUPPORTED','IDENTITY_REQUIRED']
      const err=e || new Error('SYSTEM_ERROR')
      const operation=transport.failureStage()
      journal.note(maintenance?'BT_MAINTAIN_FAILED':'CONNECT_FAILED')
      journal.note('AT_'+operation)
      const stage=known.includes(err.message)?err.message:operation
      const code=errorCode(err)
      if (code===0) {
        journal.note((err as BusinessError).code===0?'EXPLICIT_ZERO_CODE':'NO_NUMERIC_CODE')
        if (err instanceof TypeError) journal.note('EXCEPTION_TYPE')
        if (err instanceof RangeError) journal.note('EXCEPTION_RANGE')
      }
      const hint=stage==='SPP_READ_FAILED' && code===2901054?'蓝牙数据通道已断开，请在车机重新发起连接':
        (stage==='SYSTEM_ERROR'?describe(err):describe(new Error(stage)))
      this.fail(stage,code && stage!=='SYSTEM_ERROR'?hint+' · '+code:hint,code)
  }
  private deadline(t:BluetoothTransport,ms:number,code:string):void {
    clearTimeout(this.timer)
    this.timer=setTimeout(() => {
      if (this.current===t) {
        journal.note('AT_'+t.failureStage())
        this.fail(code,'等待车机超时，已关闭本轮连接',0)
      }
    },ms)
  }
  private async run(ctx:common.UIAbilityContext,car:Car,profile:string,t:BluetoothTransport,g:number,mode:number,local:string):Promise<void> {
    const cars=await paired(ctx)
    if (t!==this.current) return
    if (!cars.some((item:Car) => item.id===car.id)) throw new Error('UNPAIRED')
    journal.note(profile==='IDC23'?'PROFILE_IDC23':'PROFILE_MGU')
    journal.note('WAIT_PAIRED_CAR')
    this.render?.('WAIT_PAIRED_CAR',profile==='IDC23'?'正在连接，可在车机上发起无线连接':'请在已选车机上发起连接',true)
    this.deadline(t,60000,'BT_TIMEOUT')
    await t.accept(car.id,profile==='IDC23')
    if (t!==this.current) return
    journal.note('SPP_INPUT_READY')
    journal.note('BT_RENDER_CALL')
    this.render?.('BT_ACCEPTED','蓝牙已接入，等待车机链路协商',true)
    journal.note('BT_RENDER_DONE')
    this.deadline(t,15000,'IAP2_TIMEOUT')
    await t.handshake()
    if (t!==this.current) return
    journal.note('IAP2_LINK_ACK')
    this.deadline(t,120000,'ACCESSORY_TIMEOUT')
    this.render?.('ACCESSORY_VERIFY','正在核对附件身份与本轮交接',true)
    await t.authorize(car.id,profile,local,ctx.filesDir)
    if(t!==this.current) return
    journal.note('HANDOFF_READ_CALL')
    const handoff=credentials(g,car.id,profile)
    if (handoff.length!==3) throw new Error('INVALID_HANDOFF')
    t.handoffTaken()
    journal.note('BT_ACCESSORY_VERIFIED')
    this.deadline(t,45000,'WIFI_TIMEOUT')
    this.render?.('WIFI_JOIN','请确认系统 WLAN 连接提示',true)
    t.maintain().catch((e:Error)=>this.rejected(t,e,true))
    const joining=network.acquire(handoff[0],handoff[1],handoff[2],()=>{
      if (this.current===t) this.fail('NETWORK_CHANGED','车机网络已变化，已断开',0)
    })
    handoff.length=0
    const link=await joining.catch((e:Error)=>{
      if(this.current===t) {
        const err=e || new Error('WIFI_JOIN_FAILED')
        const known=['NETWORK_CHANGED','NO_SAME_LINK_ROUTE','WIFI_AMBIGUOUS','CANDIDATE_DENIED','INVALID_HANDOFF']
        this.fail(known.includes(err.message)?err.message:'WIFI_JOIN_FAILED',describe(err),errorCode(err))
      }
      return undefined
    })
    if (!link || t!==this.current) return
    clearTimeout(this.timer)
    journal.note('WIFI_LEASED',link.flags)
    let started=false
    try { started=runSession(g,link.netId,link.iface,mode) }
    catch(e) { this.fail('SESSION_START_FAILED','无法启动原生会话',errorCode(e as Error));return }
    if (!started) throw new Error('RUNTIME_BUSY')
    this.poll=setInterval(()=>{
      if (t!==this.current) return
      for(let i=0;i<8;i++){
        let event=0
        try { event=pollSession(g,localMedia.sessionState()) }
        catch(e) { this.fail('SESSION_POLL_FAILED','无法读取会话状态，已断开',errorCode(e as Error));return }
        if (!event) return
        if (event<0) {
          const codes=['','SESSION_ENDED','LEASE_LOST','SOCKET_FAILED','MDNS_INVITE_FAILED','RTSP_REJECTED',
            'INVALID_SETUP','RESOURCE_LOST','AUTH_REJECTED','VIDEO_FAILED','AUDIO_FAILED','SESSION_FAILED','WIFI_IAP_REJECTED','PIN_MISMATCH','HUKS_FAILED','SAP_REJECTED','SETUP_REJECTED','VERIFY_REJECTED']
          const messages=['','会话已结束','原网络或授权已失效','无法建立同网通道','未确认同网服务或车机邀请',
            '控制通道中断或车机拒绝请求','车机参数不兼容','屏幕或音频资源不可用','会话认证失败，已断开',
            '画面采集、编码或写入中断','未获得兼容的音频格式、PCM 或发送通道','会话已停止','无线附件交互失败或未获投送授权','接收端公钥与本轮交接不一致','HUKS 签名失败','附件 SAP 验签未通过','首次配对注册未通过','接收端身份验证失败']
          this.fail(codes[-event]??'SESSION_FAILED',messages[-event]??'已断开',event)
          return
        }
        if (event>=35 && event<=56) {journal.note('WIFI_'+linkEvent(event-30));continue}
        if (event===20) {journal.note('LEGACY_DNS_RESOLVED');continue}
        if (event>=21 && event<=32) {
          const checkpoints=['EVENT_SECURED','INFO_ACK','DISPLAY_SELECTED','INITIAL_MODES_ACK','CLAIM_ACK',
            'HID_MODE_WRITTEN','VIDEO_SOCKET_OPEN','AUDIO_SETUP_ACK','HID_MODE_REJECTED','VIDEO_IDR_RECOVERY','WIFI_IAP_REPLY_RX','WIFI_IAP_STALE_REPLY']
          journal.note(checkpoints[event-21])
          continue
        }
        if (event>=1300 && event<=1599) {journal.note('RTSP_STATUS',event-1000);continue}
        if (event>=100) {
          if ((mode&1)===0) localMedia.control(event)
          continue
        }
        const stages=['','LEASE_IPV4','LEASE_IPV6','MDNS_REGISTERED','ENDPOINT_BOUND','INVITE_ACCEPTED',
          'AUTHORIZED_SESSION','RECORD_ACK','STREAM_SETUP','ENCODED_IDR','VIDEO_WRITTEN','PCM_WRITTEN','CONTROL_SECURED','PAIR_VERIFY','SAP_VERIFY','MEDIA_READY','STREAMING','PAIR_SETUP','WIFI_IAP_VERIFY','WIFI_IAP_VERIFIED']
        const messages=['','已确认 IPv4 直连','已确认 IPv6 作用域','正在核对本轮服务与车机邀请','正在验证车机会话',
          '已收到并核对车机邀请','已获得本轮投送授权','车机已应答 RECORD','正在等待媒体源和系统授权',
          '已取得编码关键帧','已写入画面，车机显示尚未确认','已提交音频，车机播放尚未确认','已验证加密控制通道','正在核对接收端身份','正在核对附件证明','已写入所选媒体，等待车机反馈','正在发送，车机已回应保活。显示和出声尚未确认','正在与车机首次配对','正在验证无线附件','无线附件及车机绑定已核对']
        journal.note(stages[event])
        if (event!==5) this.render?.(stages[event],messages[event],true)
      }
    },30)
  }
  private cleanup():void {
    clearTimeout(this.timer)
    clearInterval(this.poll)
    this.current?.close()
    network.invalidate()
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
