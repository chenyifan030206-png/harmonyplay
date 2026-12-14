import audio from '@ohos.multimedia.audio'
import { abilityAccessCtrl, common } from '@kit.AbilityKit'
import { Findings, Outcome, tone } from './Observations'

// Exit early on background, including when the platform permission dialog is still pending.
class AudioCheck {
  private generation: number = 0
  private endWait: (() => void) | undefined = undefined
  private busy: boolean = false
  private wait(): Promise<void> {
    return new Promise<void>((resolve) => {
      const done = (): void => {
        clearTimeout(id)
        this.endWait = undefined
        resolve()
      }
      const id = setTimeout(done, 550)
      this.endWait = done
    })
  }
  cancel(): void {
    this.generation++
    this.endWait?.()
  }
  async run(mic: boolean, ctx: common.UIAbilityContext, f: Findings): Promise<string> {
    if (this.busy) return '请等待上一次测试结束'
    this.busy = true
    const generation = this.generation
    let input: audio.AudioCapturer | undefined = undefined
    let output: audio.AudioRenderer | undefined = undefined
    let count = 0
    let released = true
    let started = false
    if (mic) f.capture = Outcome.Untested
    else {
      f.playback = Outcome.Untested
      f.outputRoute = 'UNKNOWN'
    }
    try {
      if (!canIUse('SystemCapability.Multimedia.Audio.Core') ||
        (mic && !canIUse('SystemCapability.Multimedia.Audio.Capturer')) ||
        (!mic && !canIUse('SystemCapability.Multimedia.Audio.Renderer'))) {
        if (mic) f.capture = Outcome.Unavailable
        else f.playback = Outcome.Unavailable
        return mic ? '系统未声明音频采集能力' : '系统未声明音频播放能力'
      }
      const format: audio.AudioStreamInfo = {
        samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_48000, channels: audio.AudioChannel.CHANNEL_1,
        sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE, encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
      }
      if (mic) {
        const auth = await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(ctx,
          ['ohos.permission.MICROPHONE'])
        if (auth.authResults[0] !== 0) {
          f.capture = Outcome.Permission
          return '麦克风未授权，其他测试不受影响'
        }
        if (generation !== this.generation) return '已离开前台，请重新点击'
        const capturer = await audio.createAudioCapturer({
          streamInfo: format, capturerInfo: { source: audio.SourceType.SOURCE_TYPE_MIC, capturerFlags: 0 }
        })
        if (!capturer) return '系统未提供采集器'
        input = capturer
        if (generation === this.generation) {
          capturer.on('readData', (data: ArrayBuffer) => { if (generation === this.generation && data.byteLength > 0) count++ })
          await capturer.start()
          started = true
        }
      } else {
        const renderer = await audio.createAudioRenderer({
          streamInfo: format, rendererInfo: { usage: audio.StreamUsage.STREAM_USAGE_MUSIC, rendererFlags: 0 }
        })
        if (!renderer) return '系统未提供播放器'
        output = renderer
        if (generation === this.generation) {
          renderer.on('writeData', (data: ArrayBuffer): audio.AudioDataCallbackResult => {
            if (generation !== this.generation) {
              new Uint8Array(data).fill(0)
            } else {
              count = tone(data, count)
            }
            return audio.AudioDataCallbackResult.VALID
          })
          await renderer.start()
          started = true
          // Inspect only the output type of this active stream; never request a route change.
          if (generation === this.generation && canIUse('SystemCapability.Multimedia.Audio.Device')) {
            try {
              const routes = renderer.getCurrentOutputDevicesSync()
              if (routes.length > 1) f.outputRoute = 'MULTIPLE'
              if (routes.length === 1 && routes[0].deviceType !== audio.DeviceType.INVALID) {
                f.outputRoute = routes[0].deviceType === audio.DeviceType.BLUETOOTH_A2DP ? 'A2DP' : 'OTHER'
              }
            } catch { f.outputRoute = 'UNKNOWN' }
          }
        }
      }
      if (generation === this.generation) await this.wait()
    } catch {
      return '音频接口调用失败，可在系统设置中检查权限或音频占用'
    } finally {
      if (input !== undefined) {
        if (started) { try { await input.stop() } catch { released = false } }
        try { await input.release() } catch { released = false }
      }
      if (output !== undefined) {
        if (started) { try { await output.stop() } catch { released = false } }
        try { await output.release() } catch { released = false }
      }
      this.busy = false
    }
    if (!released) return '音频资源未确认释放，请关闭应用'
    if (generation !== this.generation) return '已离开前台，测试取消'
    if (!started || count <= 0) return '未收到有效音频回调'
    if (mic) {
      f.capture = Outcome.Authorized
      return '已收到麦克风数据，只计回调次数，不保存内容'
    }
    f.playback = Outcome.Public
    return '已向音频回调写入测试音，请自行确认是否听见'
  }
}
export const sound = new AudioCheck()
