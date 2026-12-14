import { Stage, Scenario, ScreenPreset, ScreenPage, Session, Dimensions, idle, start, advance,
  confirm, disconnect, screenSpec, fit } from '../simulator/Session'

const stages: string[] = ['待开始', '查找中', '等待确认', '模拟已连接', '已断开', '连接失败']
const scenarios: string[] = ['正常连接', '找不到车机', '连上后中断']
const screens: string[] = ['超宽屏', '16:9', '4:3']
const pages: string[] = ['首页', '媒体']

@Entry
@Component
struct Index {
  @State session: Session = idle(Scenario.Normal)
  @State preset: ScreenPreset = ScreenPreset.Wide
  @State page: ScreenPage = ScreenPage.Home
  @State playing: boolean = false
  @State guide: boolean = false
  @State previewWidth: number = 310
  private timer: number = -1

  aboutToAppear(): void {
    this.timer = setInterval(() => {
      const updated: Session = advance(this.session, Date.now())
      if (updated !== this.session) {
        this.session = updated
        if (updated.stage !== Stage.Projection) this.playing = false
      }
    }, 180)
  }
  aboutToDisappear(): void {
    this.stopTimer()
    this.end()
  }
  onPageHide(): void { this.end() }
  private stopTimer(): void {
    if (this.timer >= 0) clearInterval(this.timer)
    this.timer = -1
  }
  private busy(): boolean {
    return this.session.stage === Stage.Discovery || this.session.stage === Stage.Confirmation ||
      this.session.stage === Stage.Projection
  }
  private end(): void {
    this.session = disconnect(this.session)
    this.playing = false
    this.page = ScreenPage.Home
  }
  private screenBox(): Dimensions {
    return fit(new Dimensions(Math.min(this.previewWidth, 500), 185), screenSpec(this.preset))
  }

  @Builder
  simulatorScreen() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Button('首页').fontSize(12).height(30).onClick(() => { this.page = ScreenPage.Home })
        Button('媒体').fontSize(12).height(30).onClick(() => { this.page = ScreenPage.Media })
      }.justifyContent(FlexAlign.Start).width('100%')
      Text('虚拟车机 / ' + pages[this.page]).fontColor('#E2E8F0').fontSize(14).width('100%')
      if (this.page === ScreenPage.Media) {
        Button(this.playing ? '暂停样例' : '播放样例').fontSize(12).height(28)
          .onClick(() => { this.playing = !this.playing })
      } else {
        Text('本地模拟画面已连接').fontColor('#93C5FD').fontSize(16).width('100%')
      }
    }.justifyContent(FlexAlign.Center).padding(10)
      .width(this.screenBox().width).height(this.screenBox().height).backgroundColor('#182B48').borderRadius(12)
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        Text('HarmonyPlay').fontSize(28).fontWeight(FontWeight.Bold).fontColor('#13294B').width('100%')
        Text('鸿蒙原生 · 连接模拟').fontSize(17).fontColor('#245B9C').width('100%')
        Text('只与应用内的虚拟车机互动，不连接宝马或 Apple CarPlay。')
          .fontSize(14).fontColor('#425777').width('100%')
        Column({ space: 10 }) {
          Text('连接状态：' + stages[this.session.stage]).fontSize(19).fontWeight(FontWeight.Bold).width('100%')
          if (this.session.reason.length > 0) {
            Text(this.session.reason).fontSize(14).fontColor('#425777').width('100%')
          }
          if (this.session.stage === Stage.Confirmation) {
            Button('确认连接虚拟车机').width('100%').onClick(() => {
              this.session = confirm(this.session, Date.now())
            })
          }
          if (this.busy()) {
            Button(this.session.stage === Stage.Projection ? '断开模拟连接' : '取消连接')
              .width('100%').onClick(() => { this.end() })
          } else {
            Button(this.session.stage === Stage.Idle ? '开始模拟连接' : '重新模拟连接')
              .width('100%').onClick(() => { this.session = start(this.session, Date.now()) })
          }
        }.padding(14).borderRadius(14).backgroundColor('#FFFFFF').width('100%')

        Text('测试场景').fontSize(15).fontWeight(FontWeight.Medium).width('100%')
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(scenarios, (item: string, i: number) => {
            Button(item).fontSize(13).height(35).margin({ right: 6, bottom: 5 }).enabled(!this.busy())
              .backgroundColor(this.session.scenario === i ? '#184F95' : '#526581')
              .onClick(() => { this.session = idle(i as Scenario) })
          }, (item: string) => item)
        }.width('100%')

        Text('虚拟屏幕：' + screenSpec(this.preset).width + ' × ' + screenSpec(this.preset).height)
          .fontSize(15).fontWeight(FontWeight.Medium).width('100%')
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(screens, (item: string, i: number) => {
            Button(item).fontSize(13).height(35).margin({ right: 6, bottom: 5 })
              .backgroundColor(this.preset === i ? '#184F95' : '#526581')
              .onClick(() => { this.preset = i as ScreenPreset })
          }, (item: string) => item)
        }.width('100%')
        if (this.session.stage === Stage.Projection) {
          Column() {
            this.simulatorScreen()
          }.width('100%').onAreaChange((_oldArea: Area, area: Area) => {
            const width: number = Number.parseFloat(area.width.toString())
            if (Number.isFinite(width) && width >= 100 && Math.abs(width - this.previewWidth) > 1) {
              this.previewWidth = width
            }
          })
        }

        if (this.session.log.length > 0) {
          Column({ space: 6 }) {
            Text('本次事件').fontSize(15).fontWeight(FontWeight.Medium).width('100%')
            ForEach(this.session.log, (line: string) => {
              Text(line).fontSize(13).fontColor('#425777').width('100%')
            }, (line: string, index: number) => index.toString() + line)
          }.padding(14).borderRadius(14).width('100%').backgroundColor('#FFFFFF')
        }
        Button(this.guide ? '收起中文指南' : '查看中文指南').width('100%')
          .onClick(() => { this.guide = !this.guide })
        if (this.guide) {
          Text('1. 选“正常连接”，点击开始模拟。出现提示后确认。\n2. 切换三种屏幕比例，再试“首页”和“媒体”。媒体按钮仅改变样例状态，不播放音频。\n3. 断开后可试找不到车机或连上后中断。从失败页可切回正常场景。\n本版离线运行，无蓝牙、Wi‑Fi 或 Shizuku 授权步骤。')
            .fontSize(14).lineHeight(22).fontColor('#253A58').width('100%')
        }
      }.padding({ top: 20, bottom: 24, left: 16, right: 16 }).width('100%').constraintSize({ maxWidth: 640 })
    }.width('100%').height('100%').backgroundColor('#EEF3FA')
  }
}
