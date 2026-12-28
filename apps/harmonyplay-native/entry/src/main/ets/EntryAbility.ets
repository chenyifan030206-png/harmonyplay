import { UIAbility } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'
import { journal } from './diagnostics/GateLog'
import { session } from './session/CarSessionCoordinator'
import { localMedia } from './media/LocalMedia'
import { network } from './platform/WifiLeaseManager'
import { hdc } from './privilege/LocalHdc'

export default class EntryAbility extends UIAbility {
  onWindowStageCreate(stage:window.WindowStage):void {
    journal.init(this.context)
    stage.loadContent('pages/Index').catch(()=>journal.note('PAGE_LOAD_FAILED'))
  }
  onForeground():void { localMedia.foreground() }
  onBackground():void {
    session.stop()
    network.invalidate()
    hdc.cancel()
    localMedia.background()
  }
  onDestroy():void { this.onBackground();localMedia.stop() }
}
