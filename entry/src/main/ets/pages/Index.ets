import { common } from '@kit.AbilityKit'
import info from '@ohos.deviceInfo'
import pasteboard from '@ohos.pasteboard'
import { COMMIT_SHA } from '../Build'
import { diff, profiles, settings, Settings, VERSION, REPO } from '../config/Config'
import { failed, lastPass, tags, EventRow } from '../diagnostics/Session'
import { Step } from '../connection/BMW'
import { lab, Item } from '../platform/Store'
import { devices, radio, permission } from '../platform/Probe'
import { router } from '../platform/Router'
import { clearCredential, download, github, saveCredential } from '../platform/GitHub'

const tabs:string[]=['首页','诊断','日志','参数','历史','GitHub']
const ink='#112E43'
const blue='#135BA1'
const red='#AC3425'
const green='#006E58'
const muted='#4E6577'

@Entry
@Component
struct Index {
  @State tab:number=0
  @State message:string=''
  @State status:string=''
  @State bt:string=''
  @State net:string=''
  @State target:string=''
  @State names:string[]=[]
  @State selected:string=''
  @State running:boolean=false
  @State history:Item[]=[]
  @State item:Item|undefined=undefined
  @State logs:EventRow[]=[]
  @State paused:boolean=false
  @State filter:string='全部'
  @State severity:string='全部'
  @State search:string=''
  @State note:string=''
  @State profile:string=''
  @State draft:Settings=settings(lab.presets.draft)
  @State sha:string=''
  @State digest:string=''
  @State experiment:string='parking'
  @State token:string=''
  @State pending:boolean=false
  @State sending:boolean=false
  @State consentId:string=''
  private timer:number=-1
  private scroller:Scroller=new Scroller()

  private ctx():common.UIAbilityContext {return this.getUIContext().getHostContext() as common.UIAbilityContext}
  aboutToAppear():void {
    this.message=lab.recovered?'发现上次异常中断，请在历史中查看并决定是否上传':lab.warning
    this.draft=settings(lab.presets.draft)
    this.sync()
    this.refreshNet()
    this.timer=setInterval(()=>{
      if(lab.starting || this.running || devices.names.length!==this.names.length || lab.uploading!==this.sending) this.sync()
    },400)
  }
  aboutToDisappear():void {clearInterval(this.timer);this.token='';devices.stop()}
  onPageHide():void {this.token=''}
  private sync():void {
    this.history=lab.history.slice()
    const chosen=lab.history.find((i:Item)=>i.data.id===this.selected) || lab.history[0]
    this.item=chosen ? JSON.parse(JSON.stringify(chosen)) as Item : undefined
    if(!this.paused) this.logs=chosen?chosen.data.events.slice():[]
    this.running=lab.starting
    this.sending=lab.uploading
    this.names=devices.names.slice()
    this.bt=radio()
    this.net=router.signature || '待查询'
    this.profile=lab.presets.current.profile_id
    this.status=this.running?'测试中 · 等待阶段结果':(chosen?chosen.data.reason:'尚未测试')
  }
  private async refreshNet():Promise<void> {
    try {await router.refresh()} catch {this.net='查询不可用'}
    this.sync()
  }
  private go(t:number):void {
    this.tab=t
    this.token=''
    this.consentId=''
    this.sync()
    this.scroller.scrollTo({xOffset:0,yOffset:0})
  }
  private choose(id:string):void {
    this.selected=id
    this.note=''
    this.paused=false
    this.consentId=''
    this.sync()
  }
  private live():Item {
    const id=this.item?.data.id
    const i=lab.history.find((x:Item)=>x.data.id===id)
    if(!i) throw new Error('NO_TEST')
    return i
  }
  private async scan(scan:boolean):Promise<void> {
    try {
      if(!await permission(this.ctx())) {this.message='蓝牙授权未获准';return}
      devices.list(scan)
      this.message=scan?'扫描 10 秒，设备名仅本机显示':'请选择已配对的车机'
    } catch {this.message='请检查蓝牙及授权'}
    this.sync()
  }
  private async selectPeer(n:number):Promise<void> {
    const id=devices.ids[n]
    try {
      await devices.pair(id)
      this.target=id
      this.message='已选择设备，请在系统中确认配对完成'
    } catch {this.message='配对未完成，请在系统蓝牙中确认'}
    this.sync()
  }
  private async start():Promise<void> {
    if(lab.starting) return
    this.choose('')
    this.message=''
    this.go(1)
    try {await lab.start(this.ctx(),this.target)} catch {this.message='测试未完成，请检查本地存储和蓝牙授权'}
    this.sync()
  }
  private toggle(n:number):void {
    const i=this.live()
    if(i.job) return
    const a=i.data.feedback
    if(a.includes(n)) a.splice(a.indexOf(n),1)
    else a.push(n)
    lab.persist(i)
    this.sync()
  }
  private lines():string[] {
    return this.logs.filter((e:EventRow)=>(this.filter==='全部'||e.component===this.filter) &&
      (this.severity==='全部'||e.severity===this.severity))
      .map((e:EventRow)=>e.sequence+'  +'+e.elapsed_ms+' ms  '+e.component+' / '+e.stage+'  '+e.result+'  '+e.error_code)
      .filter((s:string)=>s.toLowerCase().includes(this.search.toLowerCase())).reverse()
  }
  private async copy():Promise<void> {
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN,this.lines().join('\n')))
      this.message='已复制当前筛选结果'
    } catch {this.message='剪贴板不可用'}
  }
  private async save():Promise<void> {
    try {await lab.exportFile(this.ctx(),this.live());this.message='导出操作结束'}
    catch {this.message='请先结束测试，检查报告和存储权限'}
  }
  private async fetchConfig():Promise<void> {
    try {this.draft=await download(this.sha,this.experiment,this.digest);this.message='已校验，请确认差异再应用'}
    catch {this.message='下载或校验失败。只接受指定版本和白名单参数，代码变更需更新 HAP'}
  }
  private apply(use:boolean):void {
    try {
      lab.presets.draft=settings(this.draft)
      lab.saveConfig(use)
      this.message=use?'已生效，下次测试使用':'已保存草稿'
      this.sync()
    } catch {this.message='范围或存储异常，未能保存'}
  }
  private async account(action:number):Promise<void> {
    this.pending=true
    try {
      if(action===0) {await saveCredential(this.token);this.message='已保存至系统资产库'}
      if(action===1) {await clearCredential();this.message='本机凭据已清除，请在 GitHub 撤销'}
      if(action===2) {
        const r=await github('/issues?state=all&per_page=100&page=1')
        this.message=r.status===200?'可读取，写权限须通过实际提交确认':'GitHub HTTP '+r.status
      }
    } catch {this.message='请检查凭据、解锁状态和网络'}
    finally {this.pending=false;this.token=''}
  }
  private async send(confirmed:boolean=false):Promise<void> {
    if(lab.uploading) return
    try {
      const i=this.live()
      if(!lab.consent && (!confirmed || this.consentId!==i.data.id)) {
        this.go(5)
        this.consentId=i.data.id
        this.message='首次上传，请确认公开范围'
        return
      }
      if(!lab.consent) lab.authorize()
      this.consentId=''
      this.message='正在检查报告与 GitHub'
      const result=await lab.upload(i)
      this.message=result==='SENT'?'上传成功，已保存 Issue 链接':'已保留报告 · '+result
    } catch {this.message='无法提交，请检查会话是否结束、脱敏校验或存储状态'}
    this.sync()
  }
  private async openIssue():Promise<void> {
    const j=this.live().job
    if(j && j.url==='https://github.com/'+REPO+'/issues/'+j.number && j.number>0) {
      try {await this.ctx().openLink(j.url)} catch {this.message='请在浏览器打开页面上的链接'}
    }
  }

  @Builder
  action(title:string,fn:()=>void,enabled:boolean=true,primary:boolean=false) {
    Button(title).fontSize(14).height(40).fontColor(primary?'#FFFFFF':blue)
      .backgroundColor(primary?blue:'#E5EFFA').enabled(enabled).onClick(fn).margin(3)
  }
  @Builder
  heading(s:string) {
    Text(s).fontSize(18).fontWeight(FontWeight.Bold).fontColor(ink).margin({top:14,bottom:4})
  }
  @Builder
  hint(s:string) {
    Text(s).fontSize(14).lineHeight(21).fontColor(muted).copyOption(CopyOptions.LocalDevice)
  }
  @Builder
  controls() {
    Flex({wrap:FlexWrap.Wrap}) {
      this.action('开始连接测试',()=>{this.start()},!this.running,true)
      this.action('停止测试',()=>{lab.stop('CANCEL')},this.running)
      this.action('一键复测',()=>{this.start()},!this.running && this.item!==undefined)
    }
  }
  @Builder
  home() {
    Column({space:8}) {
      Text('BMW  /  iDrive 8.5').fontColor('#9CDCE5').fontSize(15)
      Text(this.status).fontSize(22).fontWeight(FontWeight.Bold).fontColor(Color.White)
      Text('车机会话未建立  ·  '+this.profile).fontColor(Color.White)
      Text('蓝牙 '+this.bt+'   Wi-Fi / 网络 '+this.net).fontColor('#D8EBF6').fontSize(14)
    }.width('100%').padding(18).alignItems(HorizontalAlign.Start).backgroundColor(ink).borderRadius(18)
    this.hint('HarmonyOS '+info.majorVersion+' · API '+info.sdkApiVersion+' · '+VERSION+' Lab')
    this.hint(COMMIT_SHA)
    this.heading('选择车机')
    Flex({wrap:FlexWrap.Wrap}) {
      this.action('读取已配对',()=>{this.scan(false)},!this.running)
      this.action('搜索蓝牙',()=>{this.scan(true)},!this.running)
      this.action('刷新状态',()=>{this.refreshNet()})
    }
    ForEach(this.names,(name:string,n:number)=>{
      this.action((this.target===devices.ids[n]?'✓ ':'选择 / 配对  ')+name,()=>{this.selectPeer(n)},!this.running)
    },(name:string,n:number)=>name+n+this.target)
    this.controls()
    Flex({wrap:FlexWrap.Wrap}) {
      this.action('查看诊断',()=>{this.go(1)})
      this.action('调整测试参数',()=>{this.go(3)})
      this.action('一键上传 GitHub',()=>{this.send()},!!this.item?.data.ended && !this.sending)
    }
    this.hint('当前版本仅验证配对和车机发起的 RFCOMM 连接。未接入认证和投屏。')
  }
  @Builder
  diagnosis() {
    this.controls()
    if(this.item) {
      this.hint(this.item.data.id)
      Text('最后通过  '+lastPass(this.item.data)+'    首个失败  '+failed(this.item.data)).fontColor(red)
      ForEach(this.item.data.timeline,(s:Step)=>{
        Column({space:3}) {
          Row() {
            Text(s.stage).layoutWeight(1).fontColor(ink).fontWeight(FontWeight.Medium)
            Text(s.result).fontColor(s.result==='PASS'?green:(s.result==='NOT_RUN'?muted:red))
          }.width('100%')
          if(s.start) {
            this.hint(s.error_code+'  ·  '+s.duration_ms+' ms  ·  第 '+s.attempt+' 次')
            this.hint(s.start+'  →  '+(s.end||'进行中'))
          }
        }.alignItems(HorizontalAlign.Start).padding(12).backgroundColor(Color.White).borderRadius(12)
      },(s:Step)=>s.stage+s.result+s.attempt+s.end)
      this.heading('故障反馈 · 可多选')
      Flex({wrap:FlexWrap.Wrap}) {
        ForEach(tags,(t:string,n:number)=>{
          this.action(t,()=>{this.toggle(n)},!this.item?.job && !!this.item?.data.ended,
            this.item?.data.feedback.includes(n)===true)
        },(t:string)=>t+this.item?.data.feedback.join()+this.item?.job?.status+this.item?.data.ended)
      }
      TextArea({placeholder:'本机临时备注，切换测试后清除，不上传。请勿填写凭据',text:this.note})
        .maxLength(160).onChange((v:string)=>{this.note=v})
      this.action('一键上传 GitHub',()=>{this.send()},!!this.item.data.ended && !this.sending,true)
    } else {this.hint('选择车机后开始测试，分阶段结果将在这里显示。')}
  }
  @Builder
  logPage() {
    TextInput({placeholder:'搜索阶段或错误码',text:this.search}).onChange((s:string)=>{this.search=s})
    Flex({wrap:FlexWrap.Wrap}) {
      ForEach(['全部','Lab','Network','Bluetooth'],(v:string)=>{
        this.action(v,()=>{this.filter=v},true,this.filter===v)
      },(v:string)=>v+this.filter)
    }
    Flex({wrap:FlexWrap.Wrap}) {
      ForEach(['全部','ERROR','INFO'],(v:string)=>{
        this.action(v,()=>{this.severity=v},true,this.severity===v)
      },(v:string)=>v+this.severity)
      this.action(this.paused?'继续':'暂停',()=>{this.paused=!this.paused;this.sync()})
    }
    Flex({wrap:FlexWrap.Wrap}) {
      this.action('复制脱敏日志',()=>{this.copy()})
      this.action('导出完整报告',()=>{this.save()},!!this.item?.data.ended)
    }
    ForEach(this.lines(),(s:string)=>{this.hint(s)},(s:string)=>s)
  }
  @Builder
  configPage() {
    this.heading('BMW_ID85 · 下次测试生效')
    Flex({wrap:FlexWrap.Wrap}) {
      ForEach(['默认','稳定性','低延迟','实验'],(s:string,n:number)=>{
        this.action(s,()=>{this.draft=settings(profiles[n])})
      })
      this.action('上一个配置',()=>{this.draft=settings(lab.presets.previous)})
    }
    this.hint('邀请等待 10000–90000 ms  /  重试 0–2 次')
    Row() {
      TextInput({text:String(this.draft.invite_ms)}).type(InputType.Number).layoutWeight(1)
        .onChange((s:string)=>{this.draft.invite_ms=Number(s);this.draft.profile_id='custom'})
      TextInput({text:String(this.draft.retries)}).type(InputType.Number).layoutWeight(1)
        .onChange((s:string)=>{this.draft.retries=Number(s);this.draft.profile_id='custom'})
    }
    this.heading('从 GitHub 获取实验')
    TextInput({text:this.sha,placeholder:'已审查提交的完整 SHA'}).onChange((v:string)=>{this.sha=v})
    TextInput({text:this.experiment,placeholder:'配置名，不含扩展名'}).onChange((v:string)=>{this.experiment=v})
    TextInput({text:this.digest,placeholder:'独立核对的文件 SHA-256'}).onChange((v:string)=>{this.digest=v})
    this.action('获取并校验',()=>{this.fetchConfig()})
    this.heading('当前 → 草稿')
    this.hint(diff(lab.presets.current,this.draft))
    this.hint('当前已应用  '+this.profile)
    Flex({wrap:FlexWrap.Wrap}) {
      this.action('保存草稿',()=>{this.apply(false)})
      this.action('确认应用',()=>{this.apply(true)},!this.running,true)
    }
  }
  @Builder
  archive() {
    this.hint('保留 7 天，最多 32 MiB。待发报告单独保护。选择会话可继续上传。')
    this.action('清理已结束记录（保留待发）',()=>{lab.prune(true);this.choose('')},!this.running && !this.sending)
    ForEach(this.history,(i:Item)=>{
      Column({space:5}) {
        this.hint(i.data.started+'  ·  '+i.data.config.profile_id)
        Text(i.data.reason+' / '+(i.job?.status||'未上传')).fontColor(ink)
        this.hint(i.data.id)
        this.action('查看记录',()=>{this.choose(i.data.id);this.go(1)})
      }.width('100%').alignItems(HorizontalAlign.Start).padding(12).backgroundColor(Color.White).borderRadius(12)
    },(i:Item)=>i.data.id+i.data.reason+i.job?.status)
  }
  @Builder
  accountPage() {
    this.heading('GitHub · 公开仓库')
    this.hint(REPO)
    this.hint('使用本人 GitHub 账号生成有期限的 Fine-grained PAT。仅选择本仓库，授予 Issues 读写及 Metadata 只读。可随时在 GitHub 撤销。')
    TextInput({text:this.token,placeholder:'Fine-grained PAT'}).type(InputType.Password)
      .onChange((v:string)=>{this.token=v}).enableAutoFill(false)
    Flex({wrap:FlexWrap.Wrap}) {
      this.action('安全保存',()=>{this.account(0)},!this.pending)
      this.action('检查读取权限',()=>{this.account(2)},!this.pending)
      this.action('清除凭据',()=>{this.account(1)},!this.pending)
    }
    if(this.item) {
      this.heading('本次报告')
      this.hint(this.item.data.id+' · '+this.item.data.reason)
      this.hint('点击即授权公开提交本次脱敏诊断，包括系统大版本、API、构建、会话时间、配置、阶段、统计和故障标签。不会上传设备名、凭据、原始流量或自由文本。')
      if(this.item.job) {
        this.hint(this.item.job.status+' · 尝试 '+this.item.job.attempts+' 次')
        if(this.item.job.url) {
          this.hint(this.item.job.url)
          this.action('打开 GitHub',()=>{this.openIssue()})
        } else {
          this.hint('下次手动尝试不早于 '+new Date(this.item.job.next).toISOString())
        }
      }
      if(this.consentId===this.item.data.id) {
        this.action('同意范围并公开本次报告',()=>{this.send(true)},!this.sending,true)
      } else {
        this.action('测试上传 / 提交当前报告',()=>{this.send()},!!this.item.data.ended && !this.sending && !this.item.job?.url,true)
      }
    }
  }
  build() {
    Column({space:8}) {
      Row() {
        Text('HarmonyPlay Lab').fontSize(23).fontWeight(FontWeight.Bold).fontColor(ink).layoutWeight(1)
        Text('仅限安全停车时操作').fontColor(red).fontSize(12)
      }.padding({left:16,right:16,top:12}).width('100%')
      Row() {
        ForEach(tabs,(s:string,n:number)=>{
          Text(s).fontSize(13).fontWeight(FontWeight.Medium).textAlign(TextAlign.Center).height(36)
            .fontColor(this.tab===n?Color.White:ink).backgroundColor(this.tab===n?blue:Color.Transparent)
            .borderRadius(12).layoutWeight(1).onClick(()=>{if(n===0)this.choose('');this.go(n)})
        },(s:string)=>s+this.tab)
      }.width('96%')
      if(this.message) {
        Text(this.message).fontSize(14).fontColor(blue).width('92%').onClick(()=>{this.message=''})
      }
      Scroll(this.scroller) {
        Column({space:10}) {
          if(this.tab===0) {this.home()}
          else if(this.tab===1) {this.diagnosis()}
          else if(this.tab===2) {this.logPage()}
          else if(this.tab===3) {this.configPage()}
          else if(this.tab===4) {this.archive()}
          else {this.accountPage()}
        }.alignItems(HorizontalAlign.Start).padding({left:16,right:16,bottom:36}).width('100%')
      }.layoutWeight(1).width('100%')
    }.width('100%').height('100%').backgroundColor('#F2F5F9')
  }
}
