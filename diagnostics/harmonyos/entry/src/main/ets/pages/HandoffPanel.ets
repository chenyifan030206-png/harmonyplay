import { handoff } from '../probe/WifiHandoff'
import { HandoffLog } from '../probe/Handoff'
import { codecDeclaration } from '../probe/Codec'

@Component
export struct HandoffPanel {
  @StorageProp('hpBackground') @Watch('left') backgroundEvents: number = 0
  @State private running: boolean = false
  @State private statusLine: string = ''
  @State private selection: string = 'UNKNOWN'
  @State private peerMode: boolean = false
  @State private hostText: string = ''
  @State private pairText: string = ''
  @State private resultVisible: boolean = false
  @State private details: string = ''
  private result: HandoffLog | undefined = undefined

  private left(): void {
    this.hostText = ''
    this.pairText = ''
    handoff.stop(true)
  }
  aboutToDisappear(): void { this.left() }

  private startCheck(): void {
    if (this.running) return
    this.resultVisible = false
    this.selection = 'UNKNOWN'
    this.result = undefined
    this.details = ''
    this.statusLine = this.peerMode ? '正在核对电脑测试端…' : '正在读取当前网络…'
    this.running = true
    handoff.begin(!this.peerMode, this.hostText.trim(), this.pairText.trim(),
      (info: string) => { this.statusLine = info },
      (info: string, result: HandoffLog) => {
        this.statusLine = info + (this.peerMode ? '' : '。' + result.summary())
        this.result = result
        this.resultVisible = true
        this.running = false
      })
    this.hostText = ''
    this.pairText = ''
  }
  private show(env: string): void {
    if (!this.running && this.result !== undefined) {
      this.details = this.result.preview(env, this.selection, codecDeclaration())
    }
  }
  @Builder
  preference(code: string, display: string) {
    Button((this.selection === code ? '已选 · ' : '') + display).width('100%')
      .onClick(() => {
        this.selection = this.selection === code ? 'UNKNOWN' : code
        this.details = ''
      })
  }
  build() {
    Column({ space: 9 }) {
      Text(this.peerMode ? '离车测试台 · 仅限自有电脑' : '驻车 · 蓝牙之后的 Wi-Fi')
        .fontSize(18).fontWeight(FontWeight.Bold).fontColor('#14294A').width('100%')
      if (!this.peerMode) {
        Text('停稳并挂入 P 挡。开始后保持页面在前台，在车机操作添加设备。仅核对手机网络和套接字绑定，不主动入网、不连接车辆、不发包。')
          .fontSize(15).width('100%')
        Button('已驻车，观察 60 秒').width('100%').enabled(!this.running).onClick(() => { this.startCheck() })
      } else {
        Text('请离车，在自家可信 Wi-Fi 上运行电脑测试端。只填该工具给出的电脑地址和临时测试码，不填车机地址、配对码或密码。仅向该电脑发送一帧自绘彩条。')
          .fontSize(15).width('100%')
        TextInput({ placeholder: '电脑测试端的 IPv4 地址', text: this.hostText })
          .maxLength(15).enabled(!this.running).onChange((v: string) => { this.hostText = v })
        TextInput({ placeholder: '电脑测试端显示的八位临时码', text: this.pairText })
          .maxLength(8).enabled(!this.running).onChange((v: string) => { this.pairText = v })
        Button('仅连接我的测试端一次').width('100%')
          .enabled(!this.running && this.hostText.length > 0 && this.pairText.length === 8)
          .onClick(() => { this.startCheck() })
      }
      if (this.running) {
        Button('结束本次检查').width('100%').onClick(() => { handoff.stop(false) })
      }
      Text(this.statusLine).fontSize(15).fontColor('#215B78').width('100%')
      if (this.resultVisible) {
        if (!this.peerMode) {
          Text('选填：本次系统 Wi-Fi 入网提示（不是蓝牙配对）').fontSize(15).width('100%')
          this.preference('NOT_SEEN', '没有看到提示')
          this.preference('PENDING', '提示出现，尚未选择')
          this.preference('ACCEPTED', '已确认加入')
          this.preference('DECLINED', '已拒绝加入')
        }
        Text('仅本地预览。手机 Wi-Fi 不一定是车辆网络，测试台也不验证车机会话。').fontSize(15).width('100%')
        Button('真机 · 查看切网记录').width('100%').onClick(() => { this.show('PHONE') })
        Button('模拟器 · 查看切网记录').width('100%').onClick(() => { this.show('EMULATOR') })
        if (this.details.length > 0) {
          Text(this.details).fontSize(13).fontColor('#233E5D').width('100%').copyOption(CopyOptions.LocalDevice)
        }
      }
      Button(this.peerMode ? '返回驻车观察' : '可选：离车测试台').width('100%').enabled(!this.running)
        .onClick(() => {
          this.left()
          this.result = undefined
          this.resultVisible = false
          this.statusLine = ''
          this.details = ''
          this.peerMode = !this.peerMode
        })
    }.padding(14).borderRadius(14).backgroundColor('#FFFFFF').width('100%')
  }
}
