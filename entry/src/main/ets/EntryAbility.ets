import { UIAbility, AbilityConstant, Want } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'
import { lab } from './platform/Store'

export default class EntryAbility extends UIAbility {
  onCreate(_want:Want, launch:AbilityConstant.LaunchParam):void {
    lab.init(this.context.filesDir,launch.lastExitReason)
  }
  onWindowStageCreate(stage:window.WindowStage):void {stage.loadContent('pages/Index')}
  onForeground():void {lab.foreground=true}
  onBackground():void {lab.foreground=false;lab.stop('BACKGROUND')}
  async onDestroy():Promise<void> {lab.stop('APP_EXIT')}
}

