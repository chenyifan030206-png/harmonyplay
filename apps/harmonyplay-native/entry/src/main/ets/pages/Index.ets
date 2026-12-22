import { common, wantConstant } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { petalMaps } from '@kit.MapKit'
import { picker } from '@kit.CoreFileKit'
import { session, describe, errorCode } from '../session/CarSessionCoordinator'
import { Car, paired } from '../platform/BluetoothTransport'
import { bindingExists, phoneAddress, pickPhoneAddress } from '../platform/PhoneIdentity'
import { network } from '../platform/WifiLeaseManager'
import { localMedia } from '../media/LocalMedia'
import { journal, exportReport } from '../diagnostics/GateLog'
import { hdc } from '../privilege/LocalHdc'

@Entry
@Component
struct Index {
  @State private mirror:boolean=false
  @State private playback:boolean=false
  @State private localAddress:string=''
  @State private pairingCode:string=''
  @State private editing:boolean=true
  @State private reading:boolean=false
  @State private registered:boolean=false
  @State private addressHint:string=''
  @State private active:boolean=false
  @State private scanning:boolean=false
  @State private selected:string=''
  @State private name:string=''
  @State private profile:string=''
  @State private choices:Car[]=[]
  @State private phase:string='IDLE'
  @State private detail:string='停车后打开蓝牙和 WLAN，在系统设置中完成配对。'
  @State private music:string=''
  @State private player:string='IDLE'
  @State private settings:boolean=false
  @State private port:string=''
  @State private hdcBusy:boolean=false
  @State private privilege:string='关闭 · 仅用于读取本机网络接口'
  @State private wifi:string=''
  @State private notice:string=''
  @State private wide:boolean=false
  private prefs?:preferences.Preferences
  private viewEpoch:number=0

  private context():common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext
  }
  aboutToAppear():void {
    try {
      this.prefs=preferences.getPreferencesSync(this.context(),{name:'hp_car'})
      this.localAddress=String(this.prefs.getSync('ownBt',''))
      this.selected=String(this.prefs.getSync('car',''))
      this.profile=String(this.prefs.getSync('hardware',''))
      if (this.selected) this.name=String(this.prefs.getSync('label','上次选择的车机'))
    } catch {this.notice='无法读取选车偏好'}
    this.refreshBinding()
    this.editing=!this.configured()
    if (!this.editing) this.detail='打开蓝牙和 WLAN，点连接后请在车机上发起连接。'
    session.attach((stage:string,detail:string,active:boolean) => {
      this.active=active
      if (!active || stage==='WIFI_IAP_VERIFIED') this.refreshBinding()
      if (stage==='PAIR_CODE_REQUIRED') this.registered=false
      if (stage==='UNPAIRED' || stage==='IDENTITY_REQUIRED' || stage==='PIN_MISMATCH') this.editing=true
      this.phase=stage
      this.detail=detail
    })
    localMedia.attach((stage:string,message:string)=>{this.player=stage;this.music=message})
  }
  aboutToDisappear():void {
    this.viewEpoch++
    this.pairingCode=''
    session.detach()
    localMedia.detach()
    hdc.cancel()
  }
  private configured():boolean {
    return !!this.selected && ['IDC23','MGU'].includes(this.profile) && !!phoneAddress(this.localAddress)
  }
  private refreshBinding():void {
    try { this.registered=bindingExists(this.context().filesDir,this.selected) }
    catch { this.registered=false;this.notice='无法读取本地绑定状态，请检查应用存储与系统加密能力' }
    if (this.registered) this.pairingCode=''
  }
  private async recognize():Promise<void> {
    if (this.active || this.reading || this.scanning) return
    const epoch=++this.viewEpoch
    this.reading=true
    this.addressHint=''
    try {
      const addr=await pickPhoneAddress()
      if (epoch!==this.viewEpoch) return
      if (!addr) {
        this.addressHint='未取得唯一蓝牙地址，原值未改。请仅截取蓝牙地址一栏，或手动粘贴。'
        return
      }
      this.localAddress=addr
      this.addressHint='已识别，请核对地址后再连接。'
    } catch {
      if (epoch===this.viewEpoch) this.addressHint='选图取消或识别不可用，原值未改。可手动粘贴。'
    } finally { this.reading=false }
  }
  private remember():void {
    try {
      this.prefs?.putSync('car',this.selected)
      this.prefs?.putSync('label',this.name)
      this.prefs?.putSync('hardware',this.profile)
      this.prefs?.flush().catch(()=>{this.notice='选车偏好未保存'})
    } catch {this.notice='选车偏好未保存'}
  }
  private async choose():Promise<void> {
    if(this.active) return
    const epoch=++this.viewEpoch
    this.phase='IDLE'
    this.scanning=true
    this.choices=[]
    try {
      const cars=await paired(this.context())
      if (epoch!==this.viewEpoch) return
      this.choices=cars
      this.detail=cars.length?'请选择本人已配对的车机，再按硬件代号选择档案。':'没有已配对设备，请先前往系统蓝牙设置。'
      this.phase='IDLE'
    } catch(e) {this.detail=describe(e as Error);journal.note('PAIR_LIST_ERROR',errorCode(e as Error))}
    finally {this.scanning=false}
  }
  private connect():void {
    if(this.active) { session.stop();return }
    if (!this.selected) {this.choose();return}
    if (!['IDC23','MGU'].includes(this.profile)) { this.detail='请先选择车机硬件档案';return }
    const addr=phoneAddress(this.localAddress)
    if (!addr) {this.editing=true;this.addressHint='请核对本机蓝牙地址';return}
    if (!this.registered && !/^[0-9]{4,16}$/.test(this.pairingCode)) {this.detail='请输入 4–16 位授权配对码';return}
    this.localAddress=addr
    this.editing=false
    this.addressHint=''
    const code=this.registered?'':this.pairingCode
    this.pairingCode=''
    try {
      this.prefs?.putSync('ownBt',addr)
      this.prefs?.flush().catch(()=>{this.notice='本机地址未保存'})
      session.connect(this.context(),new Car(this.selected,this.name),this.profile,(this.mirror?1:0)+(this.playback?2:0),addr,code)
    }
    catch { this.detail='无法建立本轮记录，未发起连接' }
  }
  private async openApp(map:boolean):Promise<void> {
    this.notice=''
    localMedia.stop()
    try {
      if(map) await petalMaps.openMapHomePage(this.context())
      else {
        const options=new picker.AudioSelectOptions()
        options.maxSelectNumber=1
        const selected=await new picker.AudioViewPicker(this.context()).select(options)
        if (selected.length!==1 || !selected[0].startsWith('file://')) return
        await this.context().startAbility({action:'ohos.want.action.viewData',uri:selected[0],type:'audio/*',
          flags:wantConstant.Flags.FLAG_AUTH_READ_URI_PERMISSION})
      }
    } catch(e) { this.notice='未能打开对应应用，请检查安装与授权 · '+errorCode(e as Error) }
  }
  private async inspect():Promise<void> {
    this.hdcBusy=true
    this.privilege='等待本机 HDC 授权，请核对系统弹窗'
    journal.note('HDC_PENDING')
    try {
      const data=await hdc.request(Number(this.port))
      this.privilege='读取完成，通道已关闭 · '+data.interfaces+' 个接口 · '+(data.linkLocal?'发现':'未发现')+'链路本地 IPv6'
      journal.note('HDC_SNAPSHOT_CLOSED')
    } catch(e) {
      const err=e as Error
      const code=/^HDC_[A-Z_]{1,24}$/.test(err.message)?err.message:'HDC_UNAVAILABLE'
      this.privilege='读取失败 · '+code+' / '+errorCode(err)
      journal.note(code,errorCode(err))
    } finally {this.hdcBusy=false}
  }
  @Builder
  carPanel() {
    Column({space:14}) {
      Text('我的车机').fontSize(15).fontColor('#B2CCC8')
      Text(this.name || '尚未选择').fontSize(29).fontWeight(FontWeight.Bold).fontColor(Color.White).maxLines(2)
      if (!this.active && this.editing) {
        Button(this.choices.length?'取消选择':(this.selected?'更换车机':'选择已配对车机')).backgroundColor('#29484B')
          .enabled(!this.active && !this.scanning && !this.reading).onClick(()=>{if(this.choices.length)this.choices=[];else this.choose()})
        ForEach(this.choices,(item:Car)=>{
          Button(item.name).width('100%').backgroundColor('#304F50').onClick(()=>{
            if (this.selected!==item.id) this.profile=''
            this.pairingCode=''
            this.selected=item.id
            this.name=item.name
            this.refreshBinding()
            this.choices=[]
            this.remember()
          })
        },(item:Car)=>item.id)
        Row({space:8}) {
          ForEach(['IDC23','MGU'],(item:string)=>{
            Button(item==='IDC23'?'IDC23 · ID9':'MGU · ID7–8.5').layoutWeight(1).fontSize(14)
              .backgroundColor(this.profile===item?'#A6ECDC':'#27484C')
              .fontColor(this.profile===item?'#102B2D':'#E0F5F2')
              .enabled(!this.active && this.selected.length>0)
              .onClick(()=>{this.profile=item;this.remember()})
          })
        }.width('100%')
        Text('首次设置 · 从手机系统信息中截取“蓝牙地址”一栏，仅在本机识别。').fontSize(14).fontColor('#B2CCC8')
        Button(this.reading?'正在识别…':'从截图识别蓝牙地址').width('100%').backgroundColor('#285A63')
          .enabled(!this.reading && !this.scanning && !this.choices.length).onClick(()=>this.recognize())
        TextInput({text:this.localAddress,placeholder:'或粘贴本机蓝牙地址'}).enabled(!this.reading).maxLength(80)
          .onChange((v:string)=>{this.localAddress=v;this.addressHint=''})
        if (this.addressHint) { Text(this.addressHint).fontColor('#FFD4A5').fontSize(14) }
      } else {
        Row({space:8}) {
          Text(this.profile+'  ·  本机蓝牙 …'+this.localAddress.slice(-5)).fontColor('#B2CCC8').layoutWeight(1)
          if (!this.active) {
            Button('修改配置').backgroundColor('#29484B').onClick(()=>{this.editing=true})
          }
        }.width('100%')
      }
      if (!this.active && this.selected && !this.registered && !this.choices.length) {
        TextInput({text:this.pairingCode,placeholder:'首次 AirPlay 配对码（4–16 位数字）'}).type(InputType.NUMBER_PASSWORD)
          .enableAutoFill(false).maxLength(16).onChange((v:string)=>{this.pairingCode=v})
      }
      Text(this.phase).fontSize(13).fontColor('#92E2CF')
      Text(this.detail).fontSize(16).fontColor(Color.White).lineHeight(24)
      if (this.selected) {
        Button(this.active?'断开':(this.registered?'一键连接':'配对并连接'))
          .width('100%').height(56).fontSize(20).fontWeight(FontWeight.Bold)
          .backgroundColor(this.active?'#FFD0C8':'#8FF1D3').fontColor('#122B2E')
          .enabled(!this.reading && !this.scanning && !this.choices.length).onClick(()=>this.connect())
      }
      Text('仅连接本人授权车机。配对码不保存，验签失败会停止。')
        .fontSize(14).lineHeight(21).fontColor('#FFD4A5')
    }.width('100%').padding(20).alignItems(HorizontalAlign.Start).backgroundColor('#183538').borderRadius(24)
  }
  @Builder
  dashboard() {
    Column({space:14}) {
      Text('驻车桌面').fontSize(21).fontWeight(FontWeight.Bold).fontColor(Color.White)
      Button('↗   打开花瓣地图').height(60).width('100%').fontSize(19).backgroundColor('#285A63')
        .onClick(()=>this.openApp(true))
      Text('本机音乐').fontColor(Color.White).fontSize(20).fontWeight(FontWeight.Bold)
      Text(this.music).fontSize(15).fontColor('#B2CCC8')
      Row({space:8}) {
        Button(this.player==='IDLE'?'选曲':'停止').backgroundColor('#34535C').layoutWeight(1)
          .onClick(()=>{if(this.player==='IDLE') localMedia.choose(this.context());else localMedia.stop()})
        Button(this.player==='PLAYING'?'暂停':(this.player==='PAUSED'?'继续':'播放'))
          .enabled(['PLAYING','SELECTED','PAUSED'].includes(this.player)).layoutWeight(1)
          .backgroundColor('#247064').onClick(()=>localMedia.toggle())
      }.width('100%')
      Button('选曲并用其他应用打开').type(ButtonType.Normal).borderRadius(12)
        .backgroundColor('#29474F').onClick(()=>this.openApp(false))
      Divider().color('#38545C')
      Row({space:10}) {
        Toggle({type:ToggleType.Switch,isOn:this.mirror}).enabled(!this.active).onChange((v:boolean)=>{this.mirror=v;this.playback=false})
        Text(this.mirror?'停车镜像 · 关闭车机回控':'自绘桌面 · 仅控制本应用').fontColor(Color.White)
      }
      Row({space:10}) {
        Toggle({type:ToggleType.Switch,isOn:this.playback}).enabled(!this.active).onChange((v:boolean)=>{this.playback=v})
        Text(this.mirror?'申请系统播放音频':'申请本应用播放音频').fontColor(Color.White)
      }
      Text('仅限停车。镜像和内录须另经系统批准，进入后台会断开。受保护内容不可用。')
        .fontSize(14).lineHeight(21).fontColor('#B2CCC8')
    }.width('100%').padding(20).alignItems(HorizontalAlign.Start).backgroundColor('#1A2F39').borderRadius(24)
  }
  @Builder
  tools() {
    Column({space:12}) {
      Text('网络与隐私').fontColor(Color.White).fontSize(20).fontWeight(FontWeight.Bold)
      Button('读取本机 WLAN 状态').backgroundColor('#285A63').onClick(()=>{
        network.summary().then((s:string)=>{this.wifi=s}).catch((e:Error)=>{this.wifi='网络不唯一、已变化或不可用 · '+errorCode(e)})
      })
      if(this.wifi) { Text(this.wifi).fontColor(Color.White).lineHeight(23) }
      Text('可选 HDC · 仅在本人开启开发者模式后，填入本机无线调试端口。仅授权读取接口，不影响车机认证。')
        .fontSize(15).lineHeight(23).fontColor('#C9DBDB')
      TextInput({placeholder:'本机 HDC 端口',text:this.port}).type(InputType.Number).maxLength(5)
        .backgroundColor('#E0EDEC').fontColor('#10282A').onChange((v:string)=>{this.port=v})
      Row({space:10}) {
        Button('授权并读取').enabled(!this.hdcBusy && this.port.length>0).backgroundColor('#226B61').onClick(()=>this.inspect())
        Button('撤销并删密钥').backgroundColor('#4D4540').onClick(()=>{
          hdc.revoke().then(()=>{
            journal.note('HDC_REVOKED')
            this.privilege='本机密钥已删除。系统信任记录可在开发者选项中撤销。'
          }).catch(()=>{this.privilege='未能确认密钥删除'})
        })
      }
      Text(this.privilege).fontSize(14).fontColor('#C9DBDB')
      Button('导出脱敏记录').backgroundColor('#285A63').onClick(()=>{
        exportReport(this.context(),journal.report()).then((s:string)=>{this.notice=s})
      })
      Text('最近 128 条事件，仅手动保存。记录不含车机名称、网络地址、密钥或媒体。').fontColor('#B2CCC8').fontSize(14)
    }.width('100%').alignItems(HorizontalAlign.Start).backgroundColor('#192F32').padding(20).borderRadius(22)
  }
  build() {
    Scroll() {
      Column({space:18}) {
        Row() {
          Text('连测匣').fontSize(28).fontWeight(FontWeight.Bold).fontColor(Color.White)
          Blank()
          Text('BMW   /   0.3.2').fontSize(15).fontColor('#92E2CF')
        }.width('100%')
        if (this.wide) {
          Row({space:16}) {
            Column(){this.carPanel()}.layoutWeight(1)
            Column(){this.dashboard()}.layoutWeight(1)
          }.alignItems(VerticalAlign.Top).width('100%')
        } else {
          this.carPanel()
          this.dashboard()
        }
        Button(this.settings?'收起设置':'设置与诊断').width('100%').backgroundColor('#203E43')
          .onClick(()=>{this.settings=!this.settings})
        if(this.settings){this.tools()}
        if(this.notice){Text(this.notice).fontColor('#FAD29D')}
      }.width('100%').constraintSize({maxWidth:1100}).padding({left:18,right:18,top:32,bottom:40})
    }.width('100%').height('100%').backgroundColor('#0D1D21')
      .onAreaChange((_old:Area,area:Area)=>{this.wide=Number(area.width)>=760})
  }
}
