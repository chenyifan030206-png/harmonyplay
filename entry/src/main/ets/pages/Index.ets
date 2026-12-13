import { common } from '@kit.AbilityKit'
import info from '@ohos.deviceInfo'
import pasteboard from '@ohos.pasteboard'
import { COMMIT_SHA } from '../Build'
import { diff, profiles, settings, Settings, VERSION, REPO } from '../config/Config'
import { failed, lastPass, tags, EventRow } from '../diagnostics/Session'
import { catalog,variables } from '../config/Experiments'
import { explain } from '../github/Queue'
import { labels } from '../platform/SelfTest'
import { Step,checks } from '../connection/BMW'
import { lab, Item } from '../platform/Store'
import { devices, radio, permission } from '../platform/Probe'
import { router } from '../platform/Router'
import { readHiCarStatus } from '../platform/HiCar'
import { clearCredential, download, latest, github, saveCredential } from '../platform/GitHub'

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
  @State hicarStatus:string=''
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
  @State showTests:boolean=false
  @State simulated:boolean=false
  @State advanced:boolean=false
  @State variable:string='invite_ms'
  @State newValue:string=''
  @State preview:string=''
  @State previewDigest:string=''
  @State granted:boolean=false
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
    this.granted=lab.consent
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
  onBackPress():boolean {
    if(this.tab!==6) return false
    this.go(0)
    return true
  }
  private go(t:number):void {
    this.tab=t
    this.token=''
    this.consentId=''
    this.preview=''
    this.previewDigest=''
    if(t!==6) this.sync()
    this.scroller.scrollTo({xOffset:0,yOffset:0})
  }
  private choose(id:string):void {
    this.selected=id
    this.note=''
    this.paused=false
    this.consentId=''
    this.preview=''
    this.previewDigest=''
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
  private async start(mode:string='NEW',selected:string='ALL'):Promise<void> {
    if(lab.starting) return
    const parent=mode==='REPEAT'||mode==='COMPARE'?this.live().data:undefined
    const type=mode==='SELF_TEST'||mode==='BUILD_CAPABILITY'?mode:'BMW_FIELD'
    this.choose('')
    this.message=''
    this.go(1)
    try {
      await lab.start(this.ctx(),this.target,type,selected,parent,mode==='COMPARE'?this.variable:'',Number(this.newValue),this.simulated)
      this.sync()
      if(selected==='T10' && this.item?.data.test_type==='SELF_TEST' && this.item.data.timeline[9].error_code==='AWAIT_CONFIRM') this.showReport()
    } catch {this.message='测试未完成，请检查参数是否在范围内且已变化、存储和授权'}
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
      .map((e:EventRow)=>e.sequence+'  +'+e.elapsed_ms+' ms  '+e.component+' / '+e.stage+'  '+e.result+'  '+e.error_code+
        (e.observation?'  '+e.observation.operation+' #'+e.observation.numeric_code+' '+e.observation.duration_ms+'ms':''))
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
  private async fetchConfig(reviewed:boolean=false):Promise<void> {
    try {this.draft=reviewed?await latest():await download(this.sha,this.experiment,this.digest);this.message='已校验，请确认差异再应用'}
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
  private showReport():void {
    try {
      const i=this.live()
      const f=lab.preview(i)
      this.go(5)
      this.consentId=i.data.id
      this.previewDigest=f.digest
      this.preview=f.issue.title+'\n'+f.issue.body
      this.message='请核对即将公开的完整内容'
    } catch {this.message='未能生成安全预览，已停止提交'}
  }
  private async send(confirmed:boolean=false):Promise<void> {
    if(lab.uploading) return
    try {
      const i=this.live()
      if((!confirmed && (!lab.consent || i.data.test_type==='SELF_TEST')) ||
         (confirmed && (this.consentId!==i.data.id || this.previewDigest!==lab.preview(i).digest))) {
        this.showReport()
        return
      }
      if(!lab.consent && i.data.test_type!=='SELF_TEST') lab.authorize()
      this.preview=''
      this.consentId=''
      this.message='正在检查报告与 GitHub'
      const result=await lab.upload(i,confirmed)
      this.message=result==='SENT'?'上传成功，已保存 Issue 链接':(i.job?explain(i.job):result)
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
      .width('100%').wordBreak(WordBreak.BREAK_WORD)
  }
  @Builder
  controls() {
    Flex({wrap:FlexWrap.Wrap}) {
      this.action('开始连接测试',()=>{this.start()},!this.running && this.target.length>0,true)
      this.action('停止测试',()=>{lab.stop('CANCEL')},this.running)
      this.action('原样复测',()=>{this.start('REPEAT')},!this.running && !!this.item?.data.ended && this.item?.data.test_type==='BMW_FIELD')
    }
  }
  @Builder
  home() {
    Flex({wrap:FlexWrap.Wrap}) {
      this.action('中文操作指南',()=>{this.go(6)})
      this.action('查看诊断',()=>{this.go(1)})
    }
    Column({space:8}) {
      Text('BMW  /  iDrive 8.5').fontColor('#9CDCE5').fontSize(15)
      Text(this.status).fontSize(22).fontWeight(FontWeight.Bold).fontColor(Color.White)
      Text('停车诊断版 · 不支持无线 CarPlay 投屏').fontColor(Color.White)
      Text('蓝牙 '+this.bt+'   Wi-Fi / 网络 '+this.net).fontColor('#D8EBF6').fontSize(14)
    }.width('100%').padding(18).alignItems(HorizontalAlign.Start).backgroundColor(ink).borderRadius(18)
    this.action('手机自检 · 离车可用',()=>{this.showTests=!this.showTests},true,true)
    if(this.showTests) {
      this.hint('T04 只验证本机注册和关闭。T10 将单独预览并等待同意。')
      Flex({wrap:FlexWrap.Wrap}) {
        this.action('一键自检',()=>{this.start('SELF_TEST')},!this.running,true)
        this.action('构建能力报告',()=>{this.start('BUILD_CAPABILITY','T01')},!this.running)
        this.action(this.simulated?'环境 · 模拟器':'环境 · 手机',()=>{this.simulated=!this.simulated},!this.running)
      }
      ForEach(checks,(id:string,n:number)=>{
        this.action(id+'  '+labels[n],()=>{this.start('SELF_TEST',id)},!this.running)
      },(id:string)=>id+this.running)
    }
    this.heading('系统 HiCar')
    this.hint('仅查询状态。车机只支持 CarPlay 时，请跳过这一步。')
    this.action('查看原厂 HiCar 状态',()=>{this.hicarStatus=readHiCarStatus()},!this.running)
    if(this.hicarStatus) {
      this.hint(this.hicarStatus)
    }
    this.heading('选择车机')
    this.hint('先读取已配对设备，或搜索蓝牙，再点车机名称。配对只用于蓝牙诊断。')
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
      this.action('调整测试参数',()=>{this.go(3)})
      this.action('一键上传 GitHub',()=>{this.send()},!!this.item?.data.ended && !this.sending)
    }
    this.heading('构建信息')
    this.hint('HarmonyOS '+info.majorVersion+' · API '+info.sdkApiVersion+' · '+VERSION+' Lab · '+this.profile)
    this.hint(COMMIT_SHA)
  }
  @Builder
  diagnosis() {
    this.controls()
    if(this.item) {
      this.hint(this.item.data.test_type+' · '+this.item.data.environment+' · '+this.item.data.id)
      if(this.item.data.test_type==='SELF_TEST') {
        this.hint(this.item.job?.phase==='CONFIRMED'?'T10 回读通过':'T10 需主动上传，远端回执另存')
      }
      if(this.item.data.test_type==='BMW_FIELD' && !this.running) {
        this.heading('单变量对照 · 使用本次冻结配置')
        this.hint(JSON.stringify(this.item.data.config))
        Flex({wrap:FlexWrap.Wrap}) {
          ForEach(variables,(key:string)=>{
            this.action(key,()=>{this.variable=key},true,this.variable===key)
          },(key:string)=>key+this.variable)
        }
        TextInput({text:this.newValue,placeholder:'仅修改 '+this.variable}).type(InputType.Number)
          .onChange((v:string)=>{this.newValue=v})
        this.action('开始对照实验',()=>{this.start('COMPARE')},this.newValue.length>0 && !!this.item?.data.ended)
        this.action('恢复为配置草稿',()=>{this.draft=settings(this.live().data.config);this.go(3)})
      }
      Text('最后通过  '+lastPass(this.item.data)+'    首个失败  '+failed(this.item.data)).fontColor(red)
      ForEach(this.item.data.timeline,(s:Step)=>{
        Column({space:3}) {
          Row() {
            Text(checks.includes(s.stage)?s.stage+' '+labels[checks.indexOf(s.stage)]:s.stage).layoutWeight(1).fontColor(ink).fontWeight(FontWeight.Medium)
            Text(s.result).fontColor(s.result==='PASS'?green:(s.result==='NOT_RUN'?muted:red))
          }.width('100%')
          if(s.start) {
            this.hint(s.error_code+'  ·  '+s.duration_ms+' ms  ·  第 '+s.attempt+' 次')
            this.hint(s.start+'  →  '+(s.end||'进行中'))
          }
        }.alignItems(HorizontalAlign.Start).padding(12).backgroundColor(Color.White).borderRadius(12)
      },(s:Step)=>this.item?.data.id+s.stage+s.result+s.attempt+s.end)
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
    this.hint(catalog[0].objective+' · 适用版本 '+catalog[0].version)
    this.action('获取最新已审核实验',()=>{
      this.fetchConfig(true)
    })
    this.action('高级模式',()=>{this.advanced=!this.advanced})
    if(this.advanced) {
    TextInput({text:this.sha,placeholder:'已审查提交的完整 SHA'}).onChange((v:string)=>{this.sha=v})
    TextInput({text:this.experiment,placeholder:'配置名，不含扩展名'}).onChange((v:string)=>{this.experiment=v})
    TextInput({text:this.digest,placeholder:'独立核对的文件 SHA-256'}).onChange((v:string)=>{this.digest=v})
    this.action('获取并校验',()=>{this.fetchConfig()})
    }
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
    if(this.granted) {
      this.action('撤销持续范围授权',()=>{
        this.consentId=''
        try {lab.authorize(false);this.message='已撤销持续范围授权'}
        catch {this.message='本次已停用持续授权，撤销未能保存。请检查存储并重试'}
        this.sync()
      })
    }
    if(this.item) {
      this.heading('本次报告')
      this.action('预览实际上传内容',()=>{this.showReport()},!!this.item.data.ended && !this.sending)
      this.hint(this.item.data.id+' · '+this.item.data.reason)
      this.hint('点击即授权公开提交本次脱敏诊断，包括系统大版本、API、构建、会话时间、配置、阶段、统计和故障标签。不会上传设备名、凭据、原始流量或自由文本。')
      if(this.item.job) {
        this.hint(explain(this.item.job)+' · 尝试 '+this.item.job.attempts+' 次')
        if(this.item.job.url) {
          this.hint(this.item.job.url)
          this.action('打开 GitHub',()=>{this.openIssue()})
        } else {
          this.hint('下次手动尝试不早于 '+new Date(this.item.job.next).toISOString())
        }
      }
      if(this.consentId===this.item.data.id) {
        this.hint(this.preview)
        this.action(this.item.data.test_type==='SELF_TEST'?'仅公开本次自检并回读':'同意范围并公开本次报告',()=>{this.send(true)},!this.sending,true)
      } else {
        this.action('测试上传 / 提交当前报告',()=>{this.send()},!!this.item.data.ended && !this.sending && !this.item.job?.url,true)
      }
    }
  }
  @Builder
  guidePage() {
    this.heading('HarmonyPlay 中文操作指南')
    this.hint("首页 → 中文操作指南。上下滑动阅读，点「返回首页」或用系统返回手势退出。指南可离线打开。")
    this.heading("这版可以测什么")
    this.hint("Pura X Max 搭载鸿蒙 7，请使用已为本机签名的原生 HAP。安装失败时记下系统报错，未签名文件不能用于真机测试。")
    this.hint("这是停车诊断版。可以做手机自检、查看系统 HiCar 状态、检查普通蓝牙配对和等待车机发起串口连接。目前不能建立无线 CarPlay 会话，也不能投屏、传声或接收车机触控。")
    this.heading("第一次打开")
    this.hint("在「首页」点「手机自检 · 离车可用」，再点「一键自检」。应用会转到「诊断」。按需确认系统权限，查看「最后通过」和「首个失败」。")
    this.hint("指南不需要网络。自检中的网络与 GitHub 项目需要联网，离线时可能失败。自检不会自动公开报告。")
    this.heading("停车后检查车辆")
    this.hint("如果手机和车机都支持 HiCar，请先按车机的 HiCar 入口操作，再回「首页」点「查看原厂 HiCar 状态」。这个按钮只读取系统状态。")
    this.hint("若宝马只支持无线 CarPlay，请跳过 HiCar。打开蓝牙，点「读取已配对」。找不到车辆时，让车机进入可发现状态，再点「搜索蓝牙」。")
    this.hint("点车机名称，按系统提示确认配对，再点「开始连接测试」。配对成功只能说明普通蓝牙可用。要结束等待，请点「停止测试」。")
    this.heading("没连上怎么办")
    this.hint("回「诊断」查看失败阶段。蓝牙阶段失败时，检查权限和配对后重新选择车机。若停在 RFCOMM，说明还需确认车机是否发起了串口连接。")
    this.hint("看到 AUTH_NOT_IMPLEMENTED 表示应用尚未实现后续认证，不能据此判断车机拒绝连接。无需反复删除配对。")
    this.heading("记录与反馈")
    this.hint("在「日志」设置筛选条件，再点「复制脱敏日志」。分享前请自己核对，去掉设备标识、车架号、口令、地址和配对信息。")
    this.hint("如需查看拟公开的内容，等测试结束后进入「GitHub」，点「预览实际上传内容」。只做本地测试时无需上传。请记录手机系统版本、车机版本和测试停在哪一步。")
    this.heading("关于 Shizuku")
    this.hint("Shizuku 说明仅适用于兼容 Android 的 HyperCar。原生 HarmonyPlay 不依赖 Shizuku，无需为它开启 Android 调试。卓易通能打开 APK 也不能证明它具备车机连接权限。")
    this.heading("仅供兼容 Android 的 HyperCar 用户参考")
    this.hint("1. 从 Shizuku 项目官方渠道安装。准备一个可信 Wi‑Fi，打开安卓开发者选项，在其中开启「无线调试」。")
    this.hint("2. 在 Shizuku 里点「配对」，回系统「无线调试」页面点「使用配对码配对设备」。把系统显示的码输进 Shizuku 的通知。配对码不要发给别人。")
    this.hint("3. 回 Shizuku 点「启动」，确认页面显示正在运行。打开 HyperCar，选择「自绘车机 UI」，只给你确认来源的 HyperCar 授权。随后按 HyperCar 的车机界面连接。")
    this.hint("4. 手机重启后，通常只要重新开启无线调试并点「启动」。配对记录不在时再配对。长期不用可撤销应用授权并关闭无线调试。")
    this.heading("Android HyperCar 常见问题")
    this.hint("系统里没有安卓「无线调试」：不要把鸿蒙调试、HiCar 或卓易通的普通设置当成替代入口。Pura X Max 的原生 HarmonyPlay 不走 Shizuku。")
    this.hint("搜不到配对：确认连接的是可信 Wi‑Fi、无线调试仍开启，而且 Shizuku 通知可显示；重新打开系统配对页面。")
    this.hint("显示已配对但没运行：回 Shizuku 点「启动」再看状态。服务运行但 HyperCar 未获授权：去 Shizuku 查看已授权应用，只授权正确应用。")
    this.action('返回首页',()=>{this.go(0)},true,true)
  }

  build() {
    Column({space:8}) {
      Row() {
        Text('HarmonyPlay Lab').fontSize(23).fontWeight(FontWeight.Bold).fontColor(ink).layoutWeight(1)
        Text('仅限安全停车时操作').fontColor(red).fontSize(12)
      }.padding({left:16,right:16,top:12}).width('100%')
      if(this.tab===6) {
        this.action('返回首页',()=>{this.go(0)})
      } else {
        Row() {
          ForEach(tabs,(s:string,n:number)=>{
            Text(s).fontSize(13).fontWeight(FontWeight.Medium).textAlign(TextAlign.Center).height(36)
              .fontColor(this.tab===n?Color.White:ink).backgroundColor(this.tab===n?blue:Color.Transparent)
              .borderRadius(12).layoutWeight(1).onClick(()=>{if(n===0)this.choose('');this.go(n)})
          },(s:string)=>s+this.tab)
        }.width('96%')
      }
      if(this.message && this.tab!==6) {
        Text(this.message).fontSize(14).fontColor(blue).width('92%').onClick(()=>{this.message=''})
      }
      Scroll(this.scroller) {
        Column({space:10}) {
          if(this.tab===0) {this.home()}
          else if(this.tab===1) {this.diagnosis()}
          else if(this.tab===2) {this.logPage()}
          else if(this.tab===3) {this.configPage()}
          else if(this.tab===4) {this.archive()}
          else if(this.tab===6) {this.guidePage()}
          else {this.accountPage()}
        }.alignItems(HorizontalAlign.Start).padding({left:16,right:16,bottom:36}).width('100%')
      }.layoutWeight(1).width('100%')
    }.width('100%').height('100%').backgroundColor('#F2F5F9')
  }
}
