import { LocalMediaPanel } from './LocalMediaPanel'
import { recordCapability } from '../probe/GateLog'
import { HandoffPanel } from './HandoffPanel'
import { common } from '@kit.AbilityKit'
import { Findings, Outcome, preview, parkedPreview } from '../probe/Observations'
import { radio, loopback, wifi, systemSummary } from '../probe/NativeProbes'
import { sound } from '../probe/AudioCheck'
import { codecSummary } from '../probe/Codec'

const colors: string[] = ['#FFFFFF', '#F8D342', '#19D4DF', '#35B66E', '#C546B4', '#E94945', '#3758CD']

// A string passed by value to a builder can freeze asynchronous probe results.
@Extend(Text)
function probeDetail() {
  .fontSize(15).fontColor('#354C68').width('100%')
}

@Entry
@Component
struct Index {
  @StorageProp('hpForeground') foreground: number = 0
  @StorageProp('hpBackground') backgroundCount: number = 0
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
  @State phase: number = 0
  @State parkedText: string = ''
  @State parkedReport: string = ''
  @State screenChoice: string = 'UNKNOWN'
  @State heard: string = 'UNKNOWN'
  @State toneResult: string = ''
  private samples: Findings[] = []
  private toneFinding: Findings = new Findings()
  private pageEpoch: number = 0
  private f: Findings = new Findings()
  private canvas: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private paintedWidth: number = 0
  private paintedHeight: number = 0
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
    this.pageEpoch++
    this.parkedReport = ''
    this.pageVisible = false
    this.stop()
    sound.cancel()
    this.summary = ''
  }
  aboutToDisappear(): void {
    this.pageEpoch++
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
    // Canvas retains its contents. Only the six-unit progress strip changes each tick.
    if (this.paintedWidth !== width || this.paintedHeight !== height) {
      const span = width / colors.length
      for (let i = 0; i < colors.length; i++) {
        this.canvas.fillStyle = colors[i]
        this.canvas.fillRect(i * span, 0, span + 1, height - 6)
      }
      this.paintedWidth = width
      this.paintedHeight = height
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
  private reportAuth(stage: string, outcome: Outcome): void {
    if (outcome === Outcome.Authorized || outcome === Outcome.Public) recordCapability(stage, 'PASS', 'API_OBSERVED')
    else if (outcome === Outcome.Permission) recordCapability(stage, 'FAIL', 'PERMISSION_DENIED')
    else if (outcome === Outcome.Unavailable) recordCapability(stage, 'UNSUPPORTED', 'API_UNSUPPORTED')
    else recordCapability(stage, 'UNKNOWN', 'API_NO_RECEIPT')
  }
  private async run(task: string): Promise<void> {
    if (this.busy) return
    this.busy = true
    this.summary = ''
    try {
      if (task === 'BT') {
        this.bt = await radio(this.context(), this.f)
        this.reportAuth('BT_RADIO', this.f.radio)
      } else if (task === 'NET') {
        this.wifiText = await wifi(this.f)
        this.udpText = await loopback(this.f)
      } else if (task === 'MIC') {
        this.mic = await sound.run(true, this.context(), this.f)
        this.reportAuth('AUDIO_CAPTURE', this.f.capture)
      } else if (task === 'TONE') {
        this.playback = await sound.run(false, this.context(), this.f)
      }
    } finally { this.busy = false }
  }
  private report(env: string): void {
    if (this.busy) return
    this.f.lifecycle = this.backgroundCount > 0 && this.foreground > 1 ? Outcome.Public : Outcome.Untested
    this.summary = preview(this.f, env)
  }
  @Builder
  heading(label: string) {
    Text(label).fontSize(18).fontWeight(FontWeight.Bold).fontColor('#14294A').width('100%')
  }
  private resetParked(): void {
    if (this.busy) return
    this.samples = []
    this.phase = 0
    this.screenChoice = 'UNKNOWN'
    this.heard = 'UNKNOWN'
    this.toneResult = ''
    this.toneFinding = new Findings()
    this.parkedText = ''
    this.parkedReport = ''
  }
  private async sampleParked(): Promise<void> {
    if (this.busy || this.phase >= 3) return
    this.busy = true
    this.parkedReport = ''
    const epoch = this.pageEpoch
    const backgroundAtStart = this.backgroundCount
    const f = new Findings()
    this.parkedText = '正在采样……'
    try {
      let b = '蓝牙未授权，本轮不再请求'
      if (this.samples.length > 0 && this.samples[0].radio === Outcome.Permission) f.radio = Outcome.Permission
      else b = await radio(this.context(), f)
      if (epoch !== this.pageEpoch || backgroundAtStart !== this.backgroundCount) return
      const w = await wifi(f)
      if (epoch !== this.pageEpoch || backgroundAtStart !== this.backgroundCount) return
      const u = await loopback(f)
      if (epoch !== this.pageEpoch || backgroundAtStart !== this.backgroundCount) return
      this.samples.push(f)
      this.phase = this.samples.length
      this.parkedText = '第 ' + this.phase + ' 次：' + b + '；' + w + '；' + u
    } catch {
      this.parkedText = '未能完成本次采样，请重试。'
    } finally {
      if (epoch !== this.pageEpoch || backgroundAtStart !== this.backgroundCount) {
        this.parkedText = '采样时已离开前台，本次未记录，请重试。'
      }
      this.busy = false
    }
  }
  private async parkedTone(): Promise<void> {
    if (this.busy || this.phase !== 3) return
    this.busy = true
    this.parkedReport = ''
    this.heard = 'UNKNOWN'
    this.toneFinding = new Findings()
    const epoch = this.pageEpoch
    const backgroundAtStart = this.backgroundCount
    try {
      this.toneResult = await sound.run(false, this.context(), this.toneFinding)
      if (this.toneFinding.playback === Outcome.Public) {
        const route = this.toneFinding.outputRoute
        this.toneResult += route === 'A2DP' ? '。系统报告蓝牙 A2DP 输出，不代表特定车辆。' :
          route === 'OTHER' ? '。系统报告其他输出类型。' :
          route === 'MULTIPLE' ? '。系统报告多个输出，无法唯一判断。' : '。输出类型无法读取。'
      }
    } catch {
      this.toneFinding = new Findings()
      this.toneResult = '未能播放提示音。'
    } finally {
      if (epoch !== this.pageEpoch || backgroundAtStart !== this.backgroundCount) {
        this.toneFinding = new Findings()
        this.toneResult = '已离开前台，提示音结果作废。'
      }
      this.busy = false
    }
  }
  @Builder
  manualChoice(label: string, code: string) {
    Button((this.screenChoice === code ? '已选 · ' : '') + label).width('100%').enabled(!this.busy)
      .onClick(() => {
        this.screenChoice = this.screenChoice === code ? 'UNKNOWN' : code
        this.parkedReport = ''
      })
  }
  @Builder
  parkedPanel() {
    Column({ space: 9 }) {
      this.heading('驻车对照 · 3 次采样')
      Text('停稳并挂入 P 挡。先别在车机添加设备。仅记录手机状态，不改蓝牙设置或主动连接车辆。').probeDetail()
      if (this.phase === 0) {
        Button('已驻车，授权并记录初始状态').width('100%').enabled(!this.busy)
          .onClick(() => { this.sampleParked() })
      } else if (this.phase === 1) {
        Text('在车机打开“添加移动设备”，保持搜索窗口。').probeDetail()
        Button('记录车机搜索期间的状态').width('100%').enabled(!this.busy)
          .onClick(() => { this.sampleParked() })
      } else if (this.phase === 2) {
        Text('仅在系统设置中尝试连接自己的车辆。核对两端提示，不要记录配对码。成功或失败后返回此页。').probeDetail()
        Button('记录操作后的状态').width('100%').enabled(!this.busy)
          .onClick(() => { this.sampleParked() })
      }
      Text(this.parkedText).probeDetail()
      if (this.phase === 3) {
        Text('选填：车机上实际看到的结果（再点取消）').probeDetail()
        this.manualChoice('没有列出手机', 'NOT_LISTED')
        this.manualChoice('列出了手机', 'LISTED')
        this.manualChoice('出现配对提示', 'PAIRING_PROMPT')
        this.manualChoice('显示蓝牙媒体已连接', 'MEDIA_CONNECTED')
        this.manualChoice('提示失败', 'FAILED')
        Text('选填：先调低音量。只读本次提示音的输出类型，不会切换设备。').probeDetail()
        Button('播放短音并检查音频输出').width('100%').enabled(!this.busy)
          .onClick(() => { this.parkedTone() })
        Text(this.toneResult).probeDetail()
        if (!this.busy && this.toneFinding.playback === Outcome.Public) {
          Row({ space: 8 }) {
            Button(this.heard === 'YES' ? '已选：车内听到' : '车内听到').layoutWeight(1)
              .onClick(() => { this.heard = this.heard === 'YES' ? 'UNKNOWN' : 'YES'; this.parkedReport = '' })
            Button(this.heard === 'NO' ? '已选：未听到' : '未听到').layoutWeight(1)
              .onClick(() => { this.heard = this.heard === 'NO' ? 'UNKNOWN' : 'NO'; this.parkedReport = '' })
          }.width('100%')
        }
      }
      if (this.phase > 0) {
        Text('车机提示和听感仅为手动记录。Wi-Fi 可见、本机回环、蓝牙音频均不表示 CarPlay 已连接。').probeDetail()
        Button('真机 · 预览驻车记录').width('100%').enabled(!this.busy)
          .onClick(() => {
            this.parkedReport = parkedPreview('PHONE', this.samples, this.screenChoice, this.toneFinding, this.heard)
          })
        Button('模拟器 · 预览驻车记录').width('100%').enabled(!this.busy)
          .onClick(() => {
            this.parkedReport = parkedPreview('EMULATOR', this.samples, this.screenChoice, this.toneFinding, this.heard)
          })
        if (this.parkedReport.length > 0) {
          Text('仅本地，长按复制。退出进程后不保留。').probeDetail()
          Text(this.parkedReport).fontSize(13).fontColor('#233E5D').width('100%').copyOption(CopyOptions.LocalDevice)
        }
        Button('清空本轮并重新开始').width('100%').enabled(!this.busy)
          .onClick(() => { this.resetParked() })
      }
    }.padding(14).borderRadius(14).backgroundColor('#FFFFFF').width('100%')
  }
  build() {
    Scroll() {
      Column({ space: 12 }) {
        Text('连测匣').fontSize(23).fontWeight(FontWeight.Bold).fontColor('#13294B').width('100%')
        Text('0.2.8 ｜ 网络对照与本机单曲。未接入车机投屏。').probeDetail()
        HandoffPanel()
        LocalMediaPanel()
        this.parkedPanel()
        Column({ space: 9 }) {
          this.heading('系统与调试')
          Text(this.device).probeDetail()
          Text('原生 HAP 不使用 Android ADB、Shizuku Binder 或授权。HDC 是否已连接需在电脑端查看，本页无法判定。').probeDetail()
          Text(this.encoder).probeDetail()
        }.padding(14).borderRadius(14).backgroundColor('#FFFFFF').width('100%')
        Column({ space: 9 }) {
          this.heading('蓝牙与网络')
          Button('授权并读取蓝牙状态').width('100%').enabled(!this.busy)
            .onClick(() => { this.run('BT') })
          Text(this.bt).probeDetail()
          Text('不扫描、不配对、不修改可发现窗口。RFCOMM 无授权对端，未测试。').probeDetail()
          Button('查询 Wi-Fi 并测试本机收发').width('100%').enabled(!this.busy)
            .onClick(() => { this.run('NET') })
          Text(this.wifiText).probeDetail()
          Text(this.udpText).probeDetail()
        }.padding(14).borderRadius(14).backgroundColor('#FFFFFF').width('100%')
        Column({ space: 9 }) {
          this.heading('本机画面 · 无车机会话')
          Canvas(this.canvas).width('100%').height(90)
            .onReady(() => {
              this.paintedWidth = 0
              this.ready = true
              this.start()
            })
            .onTouch((event: TouchEvent) => {
              if (event.type !== TouchType.Down || event.touches.length === 0) return
              const p = event.touches[0]
              if (!Number.isFinite(p.x) || !Number.isFinite(p.y) || p.x < 0 || p.y < 0 ||
                p.x >= this.canvas.width || p.y >= this.canvas.height) return
              this.point = '本机触摸 x = ' + Math.round(p.x) + '，y = ' + Math.round(p.y)
              this.f.touch = Outcome.Public
              this.summary = ''
            })
          Text('绘制帧 ' + this.frame + ' · ' + (this.paused ? '已暂停' : this.rate)).probeDetail()
          Text(this.point).probeDetail()
          Button(this.paused ? '继续绘制' : '暂停绘制').width('100%').onClick(() => {
            this.paused = !this.paused
            if (this.paused) this.stop()
            else this.start()
          })
          Text('仅统计本应用 Canvas 绘制调用，不表示显示刷新率或车机帧率。').probeDetail()
        }.padding(14).borderRadius(14).backgroundColor('#FFFFFF').width('100%')
        Column({ space: 9 }) {
          this.heading('声音与前后台')
          Text('请先调低媒体音量。测试音约 0.3 秒，不改变音量设置。').probeDetail()
          Button('播放短提示音').width('100%').enabled(!this.busy).onClick(() => { this.run('TONE') })
          Text(this.playback).probeDetail()
          Text('麦克风可选。授权后短暂读取约半秒，不录存、不回放、不上传。').probeDetail()
          Button('授权并检查麦克风').width('100%').enabled(!this.busy).onClick(() => { this.run('MIC') })
          Text(this.mic).probeDetail()
          Text('回桌面再打开本应用，查看本进程回调：前台 ' + this.foreground + ' 次、后台 ' + this.backgroundCount + ' 次。非后台保活测试。').probeDetail()
        }.padding(14).borderRadius(14).backgroundColor('#FFFFFF').width('100%')
        Column({ space: 9 }) {
          this.heading('脱敏摘要 · 仅本地预览')
          Text('按实际运行环境选择。OBSERVED 表示该项有 API 回执，不代表蓝牙已开启、Wi-Fi 已连接或车机已显示。请结合上方结果判断。').probeDetail()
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
