import { common } from '@kit.AbilityKit'
import { localMedia } from '../probe/LocalMedia'

@Component
export struct LocalMediaPanel {
  @State phase: string = 'IDLE'
  @State message: string = ''

  aboutToAppear(): void {
    localMedia.attach((phase: string, message: string) => {
      this.phase = phase
      this.message = message
    })
  }
  aboutToDisappear(): void { localMedia.detach() }

  build() {
    Column({ space: 9 }) {
      Text('本机单曲').fontSize(18).fontWeight(FontWeight.Bold).fontColor('#14294A').width('100%')
      Text('使用真机时，请先在上方选择“真机”，否则按主机测试记录。')
        .fontSize(15).fontColor('#354C68').width('100%')
      Text('仅播放你选择的未加密音频，不记录文件名。切到后台即停止。本机播放不代表车机收到声音，未接入导航或车载投屏。')
        .fontSize(15).fontColor('#354C68').width('100%')
      if (this.phase === 'IDLE' || this.phase === 'PICKING') {
        Button('选择音频').width('100%').enabled(this.phase === 'IDLE').onClick(() => {
          localMedia.choose(this.getUIContext().getHostContext() as common.UIAbilityContext)
        })
      } else {
        Row({ space: 8 }) {
          Button(this.phase === 'PLAYING' ? '暂停' : (this.phase === 'PAUSED' ? '继续' : '播放'))
            .layoutWeight(1).enabled(this.phase === 'SELECTED' || this.phase === 'PAUSED' || this.phase === 'PLAYING')
            .onClick(() => { localMedia.toggle() })
          Button('停止').layoutWeight(1).enabled(this.phase !== 'CLOSING').onClick(() => { localMedia.stop() })
        }.width('100%')
      }
      Text(this.message).fontSize(15).fontColor('#354C68').width('100%')
    }.padding(14).borderRadius(14).backgroundColor('#FFFFFF').width('100%')
  }
}
