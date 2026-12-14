import { UIAbility } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'
import { sound } from './probe/AudioCheck'

export default class EntryAbility extends UIAbility {
  onWindowStageCreate(stage: window.WindowStage): void {
    stage.loadContent('pages/Index')
  }
  onForeground(): void {
    AppStorage.setOrCreate('hpForeground', (AppStorage.get<number>('hpForeground') ?? 0) + 1)
  }
  onBackground(): void {
    sound.cancel()
    AppStorage.setOrCreate('hpBackground', (AppStorage.get<number>('hpBackground') ?? 0) + 1)
  }
  onDestroy(): void { sound.cancel() }
}
