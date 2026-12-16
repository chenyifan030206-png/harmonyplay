import { dualBench } from './probe/DualStackBench'
import { localMedia } from './probe/LocalMedia'
import { UIAbility } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'
import { sound } from './probe/AudioCheck'

export default class EntryAbility extends UIAbility {
  onWindowStageCreate(stage: window.WindowStage): void {
    try {
      stage.loadContent('pages/Index').catch(() => { console.error('Native probe page failed to load') })
    } catch {
      console.error('Native probe page unavailable')
    }
  }
  onForeground(): void {
    dualBench.foreground()
    localMedia.foreground()
    AppStorage.setOrCreate('hpForeground', (AppStorage.get<number>('hpForeground') ?? 0) + 1)
  }
  onBackground(): void {
    sound.cancel()
    dualBench.background(); localMedia.background()
    AppStorage.setOrCreate('hpBackground', (AppStorage.get<number>('hpBackground') ?? 0) + 1)
  }
  onDestroy(): void { sound.cancel(); dualBench.background(); localMedia.background() }
}
