import { common } from '@kit.AbilityKit'
import { Findings, Outcome, preview } from '../probe/Observations'
import { radio, loopback, wifi, systemSummary } from '../probe/NativeProbes'
import { sound } from '../probe/AudioCheck'
import { codecSummary } from '../probe/Codec'

const colors: string[] = ['#FFFFFF', '#F8D342', '#19D4DF', '#35B66E', '#C546B4', '#E94945', '#3758CD']

@Entry
@Component
struct Index {
  @StorageProp('hpForeground') foreground: number = 0
  @StorageProp('hpBackground') background: number = 0
  @State bt: string = '未检查'
  @State wifiText: string = '未检查'
  @State udpText: string = '未检查'
  @State mic: string = '未检查'
  @State playback: string = '未检查'
  @State busy: boolean = false
  @State frame: number = 0
  @State rate: string = '等待采样'
  @State point: string = '触碰彩条查看本机坐标'
  @State paused: boolean = false
  @State summary: string = ''
  @State device: string = systemSummary()
  @State encoder: string = codecSummary()
  private f: Findings = new Findings()
  private canvas: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private ticker: number = -1
  private ready: boolean = false
  private pageVisible: boolean = false
  private startTime: number = 0
  private first: number = 0

  private context(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext
  }
  onPageShow(): void {
    this.pageVisible = true
    this.start()
  }
  onPageHide(): void {
    this.pageVisible = false
    this.stop()
    sound.cancel()
    this.summary = ''
  }
  aboutToDisappear(): void {
    this.stop()
    sound.cancel()
  }
  private stop(): void {
    if (this.ticker >= 0) clearInterval(this.ticker)
    this.ticker = -1
  }
  private start(): void {
    if (!this.ready || !this.pageVisible || this.paused || this.ticker >= 0) return
    this.startTime = Date.now()
    this.first = this.frame
    this.rate = '等待采样'
    this.ticker = setInterval(() => { this.draw() }, 33)
  }
  private draw(): void {
    const width = this.canvas.width
    const height = this.canvas.height
    if (width < 1 || height < 8) return
    const span = width / colors.length
    for (let i = 0; i < colors.length; i++) {
      this.canvas.fillStyle = colors[i]
      this.canvas.fillRect(i * span, 0, span + 1, height - 6)
    }
    this.canvas.fillStyle = '#172C46'
    this.canvas.fillRect(0, height - 6, width, 6)
    this.canvas.fillStyle = '#74EBF0'
    this.canvas.fillRect(0, height - 6, width * ((this.frame % 90) + 1) / 90, 6)
    this.f.display = Outcome.Public
    this.frame++
    const now = Date.now()
    const elapsed = now - this.startTime
    if (elapsed >= 1000 || elapsed < 0) {
      this.rate = elapsed > 0 ? ((this.frame - this.first) * 1000 / elapsed).toFixed(1) + ' 次/秒' : '等待采样'
      this.startTime = now
      this.first = this.frame
    }
  }
  private async run(task: string): Promise<void> {
    if (this.busy) return
    this.busy = true
    this.summary = ''
    try {
      if (task === 'BT') {
        this.bt = await radio(this.context(), this.f)
      } else if (task === 'NET') {
        this.wifiText = await wifi(this.f)
        this.udpText = await loopback(this.f)
      } else if (task === 'MIC') {
        this.mic = await sound.run(true, this.context(), this.f)
      } else if (task === 'TONE') {
        this.playback = await sound.run(false, this.context(), this.f)
      }
    } finally { this.busy = false }
  }
  private report(env: string): void {
    if (this.busy) return
    this.f.lifecycle = this.background > 0 && this.foreground > 1 ? Outcome.Public : Outcome.Untested
    this.summary = preview(this.f, env)
  }
  @Builder
  heading(label: string) {
    Text(label).fontSize(18).fontWeight(FontWeight.Bold).fontColor('#14294A').width('100%')
  }
  @Builder
  note(detail: string) {
    Text(detail).fontSize(15).fontColor('#354C68').width('100%')
  }
  build() {
    Scroll() {
      Column({ space: 12 }) {
        Text('HarmonyPlay · 原生诊断').fontSize(23).fontWeight(FontWeight.Bold).fontColor('#13294B').width('100%')
        this.note('0.2.0 ｜ 本机功能检查，不发起 CarPlay 会话。请在离车或停车时操作。')
        Column({ space: 9 }) {
          this.heading('系统与调试')
          this.note(this.device)
          this.note('原生 HAP 不使用 Android ADB、Shizuku Binder 或授权。HDC 是否已连接需在电脑端查看，本页无法判定。')
          this.note(this.encoder)
        }.padding(14).borderRadius(14).backgroundColor('#FFFFFF').width('100%')
        Column({ space: 9 }) {
          this.heading('蓝牙与网络')
          Button('授权并读取蓝牙状态').width('100%').enabled(!this.busy)
            .onClick(() => { this.run('BT') })
          this.note(this.bt)
          this.note('不扫描、不配对、不修改可发现窗口。RFCOMM 无授权对端，未测试。')
          Button('查询 Wi-Fi 并测试本机收发').width('100%').enabled(!this.busy)
            .onClick(() => { this.run('NET') })
          this.note(this.wifiText)
          this.note(this.udpText)
        }.padding(14).borderRadius(14).backgroundColor('#FFFFFF').width('100%')
        Column({ space: 9 }) {
          this.heading('本机画面 · 无车机会话')
          Canvas(this.canvas).width('100%').height(90)
            .onReady(() => { this.ready = true; this.start() })
            .onTouch((event: TouchEvent) => {
              if (event.type !== TouchType.Down || event.touches.length === 0) return
              const p = event.touches[0]
              this.point = '本机触摸 x = ' + Math.round(p.x) + '，y = ' + Math.round(p.y)
              this.f.touch = Outcome.Public
              this.summary = ''
            })
          this.note('绘制帧 ' + this.frame + ' · ' + (this.paused ? '已暂停' : this.rate))
          this.note(this.point)
          Button(this.paused ? '继续绘制' : '暂停绘制').width('100%').onClick(() => {
            this.paused = !this.paused
            if (this.paused) this.stop()
            else this.start()
          })
          this.note('仅统计本应用 Canvas 绘制调用，不表示显示刷新率或车机帧率。')
        }.padding(14).borderRadius(14).backgroundColor('#FFFFFF').width('100%')
        Column({ space: 9 }) {
          this.heading('声音与前后台')
          this.note('请先调低媒体音量。测试音约 0.3 秒，不改变音量设置。')
          Button('播放短提示音').width('100%').enabled(!this.busy).onClick(() => { this.run('TONE') })
          this.note(this.playback)
          this.note('麦克风可选。授权后短暂读取约半秒，不录存、不回放、不上传。')
          Button('授权并检查麦克风').width('100%').enabled(!this.busy).onClick(() => { this.run('MIC') })
          this.note(this.mic)
          this.note('回桌面再打开本应用，查看本进程回调：前台 ' + this.foreground + ' 次、后台 ' + this.background + ' 次。非后台保活测试。')
        }.padding(14).borderRadius(14).backgroundColor('#FFFFFF').width('100%')
        Column({ space: 9 }) {
          this.heading('脱敏摘要 · 仅本地预览')
          this.note('按实际运行环境选择。OBSERVED 表示该项有 API 回执，不代表蓝牙已开启、Wi-Fi 已连接或车机已显示。请结合上方结果判断。')
          Button('我在模拟器上，生成摘要').width('100%').enabled(!this.busy)
            .onClick(() => { this.report('EMULATOR') })
          Button('我在真机上，生成摘要').width('100%').enabled(!this.busy)
            .onClick(() => { this.report('PHONE') })
          if (this.summary.length > 0) {
            Text(this.summary).fontSize(13).fontColor('#233E5D').width('100%').copyOption(CopyOptions.LocalDevice)
            Button('收起').width('100%').onClick(() => { this.summary = '' })
          }
        }.padding(14).borderRadius(14).backgroundColor('#FFFFFF').width('100%')
      }.padding(16).width('100%')
    }.width('100%').height('100%').backgroundColor('#F2F5F9')
  }
}
