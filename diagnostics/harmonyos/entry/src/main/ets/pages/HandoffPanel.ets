import { common } from '@kit.AbilityKit'
import { dualBench } from '../probe/DualStackBench'
import { buildName, sourceCommit, declarePhone, recordProviderBoundary, summaryJson, timelineJsonl, exportReport } from '../probe/GateLog'

@Component
export struct HandoffPanel {
  @StorageProp('hpBackground') @Watch('leave') backgroundEvents: number = 0
  @State private phone: boolean = false
  @State private family: number = 4
  @State private peer: string = ''
  @State private port: string = ''
  @State private code: string = ''
  @State private busy: boolean = false
  @State private saving: boolean = false
  @State private statusLine: string = ''
  @State private row4: string[] = ['未测','未测','未测','未测','未测']
  @State private row6: string[] = ['未测','未测','未测','未测','未测']
  @State private preview: string = ''
  @State private timeline: boolean = false
  @State private saved: string = ''

  aboutToAppear(): void { declarePhone(false) }
  private leave(): void {
    this.peer = ''
    this.port = ''
    this.code = ''
    this.preview = ''
    dualBench.cancel()
  }
  aboutToDisappear(): void { this.leave() }
  private choose(family: number): void {
    this.leave()
    this.family = family
    this.statusLine = ''
  }
  private startCheck(): void {
    if (this.busy || this.saving) return
    this.preview = ''
    this.saved = ''
    this.busy = true
    this.statusLine = '正在核对当前 Wi-Fi…'
    if (this.family === 0 || this.family === 4) this.row4 = ['未测','未测','未测','未测','未测']
    if (this.family === 0 || this.family === 6) this.row6 = ['未测','未测','未测','未测','未测']
    dualBench.start(this.family, true, this.peer.trim(), Number(this.port), this.code,
      (note: string, a: string[], b: string[], done: boolean) => {
        if (a.length === 5 && this.family !== 6) this.row4 = a
        if (b.length === 5 && this.family !== 4) this.row6 = b
        this.statusLine = note
        if (done) this.busy = false
      })
    this.peer = ''
    this.port = ''
    this.code = ''
  }
  private async save(): Promise<void> {
    if (this.saving || this.busy || !this.preview) return
    this.saving = true
    try {
      this.saved = await exportReport(this.getUIContext().getHostContext() as common.UIAbilityContext,
        this.preview, this.timeline)
    } finally { this.saving = false }
  }
  @Builder
  private resultRow(title: string, row: string[]) {
    Row() {
      Text(title).fontSize(12).layoutWeight(1)
      Text(row[0]).fontSize(12).layoutWeight(1)
      Text(row[1]).fontSize(12).layoutWeight(1)
      Text(row[2]).fontSize(12).layoutWeight(1)
      Text(row[3]).fontSize(12).layoutWeight(1)
      Text(row[4]).fontSize(12).layoutWeight(1)
    }.width('100%')
  }
  build() {
    Column({ space: 9 }) {
      Text('网络对照 · ' + buildName + ' / ' + sourceCommit.slice(0, 10))
        .fontSize(18).fontWeight(FontWeight.Bold).fontColor('#14294A').width('100%')
      Text('先选实际环境。切换环境不会更改已记录的结果。').fontSize(14).width('100%')
      Row({ space: 6 }) {
        Button(this.phone ? '已选：真机' : '真机').layoutWeight(1)
          .onClick(() => { this.phone = true; declarePhone(true) })
        Button(this.phone ? '模拟器' : '已选：模拟器').layoutWeight(1)
          .onClick(() => { this.phone = false; declarePhone(false) })
      }.enabled(!this.busy && !this.saving).width('100%')
      Row({ space: 6 }) {
        Button('IPv4 台架').layoutWeight(1).onClick(() => { this.choose(4) })
        Button('IPv6 台架').layoutWeight(1).onClick(() => { this.choose(6) })
      }.enabled(!this.busy && !this.saving).width('100%')
      Button('驻车网络观察').width('100%').enabled(!this.busy && !this.saving).onClick(() => { this.choose(0) })
      if (this.family === 0) {
        Text('停稳并挂入 P 挡，在系统确认当前 Wi-Fi 属于自己的车辆。前台只读 60 秒，不向车机发包。与另一应用分时观察，不能证明同一租约。')
          .fontSize(14).width('100%')
        Button('已驻车并核对 Wi-Fi，开始观察').width('100%').enabled(!this.busy && !this.saving)
          .onClick(() => { this.startCheck() })
      } else {
        Text('IPv' + this.family + ' · 仅离车使用。在自有可信 Wi-Fi 上运行电脑测试端，确认手机使用同一 Wi-Fi。只填本轮台架信息，不填车机地址、配对码或密码。每次仅连接一次。')
          .fontSize(14).width('100%')
        TextInput({text:this.peer,placeholder:this.family === 4 ? '电脑私网 IPv4 地址' : '电脑 IPv6 链路本地或 ULA 地址，不含 % 后缀'})
          .maxLength(39).enabled(!this.busy).onChange((v: string) => { this.peer = v })
        TextInput({text:this.port,placeholder:'测试端口 1024–65535'}).type(InputType.Number).maxLength(5)
          .enabled(!this.busy).onChange((v: string) => { this.port = v })
        TextInput({text:this.code,placeholder:'八位临时测试码'}).type(InputType.Password).maxLength(8)
          .enabled(!this.busy).onChange((v: string) => { this.code = v })
        Button('确认同网与自有电脑，开始 IPv' + this.family).width('100%')
          .enabled(!this.busy && !this.saving && this.peer.length > 0 && this.port.length > 0 && this.code.length === 8)
          .onClick(() => { this.startCheck() })
      }
      if (this.busy) {
        Button('取消本次检查').width('100%').onClick(() => { dualBench.cancel() })
      }
      this.resultRow('网络',['源地址','直连','绑定','TCP','回执'])
      this.resultRow('IPv4',this.row4)
      this.resultRow('IPv6',this.row6)
      Text(this.statusLine).fontSize(14).fontColor('#215B78').width('100%')
      Text('记录仅限本进程。完成台架、驻车与本机播放后，再预览并保存。退出进程前请保存，应用不自动上传。').fontSize(14).width('100%')
      Row({space:6}) {
        Button('预览摘要').layoutWeight(1).onClick(() => {
          this.timeline = false; recordProviderBoundary(); this.preview = summaryJson(); this.saved = ''
        })
        Button('预览时间线').layoutWeight(1).onClick(() => {
          this.timeline = true; recordProviderBoundary(); this.preview = timelineJsonl(); this.saved = ''
        })
      }.enabled(!this.busy && !this.saving).width('100%')
      if (this.preview.length > 0) {
        Text(this.preview).fontSize(12).width('100%').copyOption(CopyOptions.LocalDevice)
        Button(this.timeline ? '确认保存 timeline.jsonl' : '确认保存 summary.json').width('100%')
          .enabled(!this.busy && !this.saving).onClick(() => { this.save() })
        Button('收起').width('100%').onClick(() => { this.preview = '' })
      }
      Text(this.saved).fontSize(14).width('100%')
    }.padding(14).borderRadius(14).backgroundColor('#FFFFFF').width('100%')
  }
}
