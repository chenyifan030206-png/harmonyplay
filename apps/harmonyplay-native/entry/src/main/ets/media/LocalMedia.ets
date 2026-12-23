import { common } from '@kit.AbilityKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { fileIo, picker } from '@kit.CoreFileKit'
import { media } from '@kit.MediaKit'
import { journal } from '../diagnostics/GateLog'

// Foreground only. The picker can itself obscure our ability: it never opens a
// file or plays audio. A separate, foreground button press is always required.
type MediaView = (phase: string, message: string) => void

class LocalMedia {
  private observer: MediaView | undefined = undefined
  private active: boolean = false
  private epoch: number = 0
  private phase: string = 'IDLE'
  private uri: string = ''
  private player: media.AVPlayer | undefined = undefined
  private file: fileIo.File | undefined = undefined
  private timer: number = -1
  private progressed: boolean = false

  attach(view: MediaView): void {
    this.observer = view
    view(this.phase, '请先选择一首本机音频。')
  }
  detach(): void {
    this.observer = undefined
    this.stop()
  }
  foreground(): void { this.active = true }
  background(): void {
    this.active = false
    if (this.phase !== 'PICKING') this.stop()
  }
  private show(phase: string, message: string): void {
    this.phase = phase
    this.observer?.(phase, message)
  }
  private disarm(): void {
    if (this.timer >= 0) clearTimeout(this.timer)
    this.timer = -1
  }
  private arm(id: number): void {
    this.disarm()
    this.timer = setTimeout(() => {
      if (id === this.epoch) this.fail(id, '播放没有进展，请重新选曲。')
    }, 10000)
  }
  private fail(id: number, message: string, code: string = 'MEDIA_NOT_STARTED'): void {
    if (id !== this.epoch) return
    this.finish(message)
    journal.note(code)
  }
  private error(id: number, err: BusinessError): void {
    if (id !== this.epoch) return
    if (err?.code === 201 || err?.code === 13900012) {
      this.fail(id, '未获文件读取授权。可在系统选择器中重新选择。', 'PERMISSION_DENIED')
    } else if (err?.code === 801) {
      this.fail(id, '本机不提供所需的媒体接口。', 'API_UNSUPPORTED')
    } else {
      this.fail(id, '无法读取或播放，请选择本机未加密的音频。')
    }
  }
  async choose(ctx: common.UIAbilityContext): Promise<void> {
    if (!this.active || this.phase !== 'IDLE') return
    const id = ++this.epoch
    this.progressed = false
    this.show('PICKING', '请在系统选择器中选择一首音频。')
    try {
      if (!canIUse('SystemCapability.FileManagement.UserFileService') ||
          !canIUse('SystemCapability.FileManagement.File.FileIO') ||
          !canIUse('SystemCapability.Multimedia.Media.AVPlayer')) {
        this.fail(id, '本机缺少音频选择或播放接口。', 'API_UNSUPPORTED')
        return
      }
      const options = new picker.AudioSelectOptions()
      options.maxSelectNumber = 1
      const selected = await new picker.AudioViewPicker(ctx).select(options)
      if (id !== this.epoch) return
      if (selected.length === 0) {
        this.stop()
        return
      }
      if (selected.length !== 1 || !selected[0].startsWith('file://')) {
        this.fail(id, '请选择一首本机音频。')
        return
      }
      this.uri = selected[0]
      this.show('SELECTED', '已选一首音频。调低系统音量后点播放。')
    } catch (e) { this.error(id, e as BusinessError) }
  }
  // Preserve the native dashboard in bits 0–1. Bits 2–3 carry the real
  // playback state for explicitly subscribed receivers. 3 means transitioning.
  sessionState():number {
    const playback=this.phase==='PLAYING'?1:(this.phase==='PAUSED'?2:(this.phase==='BUSY'?3:0))
    return this.displayState() | ((this.active?playback:0)<<2)
  }
  displayState():number {
    if (!this.active) return 0
    if (this.phase==='PLAYING') return 2
    return this.phase==='PAUSED' || this.phase==='SELECTED' ? 1 : 0
  }
  control(action:number):void {
    const state=this.displayState()
    if (state===0) return
    if (action===101) this.stop()
    else if (action===100 || (action===102 && state===1) || (action===103 && state===2)) this.toggle()
  }
  async toggle(): Promise<void> {
    if (!this.active) return
    const id = this.epoch
    try {
      const player = this.player
      if (player && (this.phase === 'PLAYING' || this.phase === 'PAUSED')) {
        const pause = this.phase === 'PLAYING'
        this.show('BUSY', pause ? '正在暂停…' : '正在继续…')
        this.arm(id)
        if (pause) await player.pause()
        else await player.play()
      } else if (this.phase === 'SELECTED') {
        this.show('BUSY', '正在打开音频…')
        this.arm(id)
        const file = await fileIo.open(this.uri, fileIo.OpenMode.READ_ONLY)
        if (id !== this.epoch) {
          await fileIo.close(file)
          return
        }
        this.uri = ''
        this.file = file
        const p = await media.createAVPlayer()
        if (!p) {
          this.fail(id, '系统未能创建播放器。')
          return
        }
        if (id !== this.epoch) {
          await p.release()
          return
        }
        this.player = p
        p.on('error', (e: BusinessError) => { this.error(id, e) })
        p.on('mediaKeySystemInfoUpdate', () => { this.fail(id, '不支持受保护的音频。') })
        p.on('stateChange', (state: media.AVPlayerState) => { this.changed(id, p, state) })
        p.on('timeUpdate', (ms: number) => {
          if (id !== this.epoch || !this.active || this.phase !== 'PLAYING' || ms <= 0 || !Number.isFinite(ms)) return
          this.disarm()
          if (this.progressed) return
          this.progressed = true
          this.show('PLAYING', '本机播放中')
          journal.note('LOCAL_PLAYBACK_PROGRESS')
        })
        const source: media.AVFileDescriptor = { fd: file.fd }
        p.fdSrc = source
      }
    } catch (e) { this.error(id, e as BusinessError) }
  }
  private async changed(id: number, p: media.AVPlayer, state: media.AVPlayerState): Promise<void> {
    if (id !== this.epoch || !this.active) return
    try {
      if (state === 'initialized') await p.prepare()
      else if (state === 'prepared') await p.play()
      else if (state === 'playing') {
        this.show('PLAYING', this.progressed ? '已继续播放。' : '正在播放，等待进度回调。')
        this.arm(id)
      } else if (state === 'paused') {
        this.disarm()
        this.show('PAUSED', '已暂停。')
      } else if (state === 'completed') {
        if (this.progressed) this.finish('播放结束。')
        else this.fail(id, '播放结束，但未观察到有效进度。')
      } else if (state === 'error' || state === 'released' || state === 'stopped') {
        this.fail(id, '系统播放器已中断。')
      }
    } catch (e) { this.error(id, e as BusinessError) }
  }
  stop(): void {
    if (this.phase === 'IDLE' || this.phase === 'CLOSING') return
    this.finish('已停止。再次播放请重新选曲。')
    if (!this.progressed) journal.note('USER_CANCELLED')
  }
  private async finish(message: string): Promise<void> {
    // Invalidate callbacks before stop/release: both can emit state changes.
    this.epoch++
    this.disarm()
    this.uri = ''
    const p = this.player
    const f = this.file
    this.player = undefined
    this.file = undefined
    this.show('CLOSING', '正在释放音频资源…')
    let clean = true
    if (p) {
      try {
        if (p.state === 'playing' || p.state === 'paused' || p.state === 'prepared') await p.stop()
      } catch { /* Release is still required even if stop failed. */ }
      try { await p.release() } catch { clean = false }
    }
    if (f) {
      try { await fileIo.close(f) } catch { clean = false }
    }
    this.show('IDLE', clean ? message : '音频资源未确认释放，请关闭应用。')
  }
}

export const localMedia = new LocalMedia()
