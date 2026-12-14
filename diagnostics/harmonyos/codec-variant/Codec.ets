import hpcodec from 'libhpcodec.so'

export function codecSummary(): string {
  try {
    if (!canIUse('SystemCapability.Multimedia.Media.CodecBase')) {
      return '系统未声明 CodecBase，未进行编码。'
    }
    const level: number = hpcodec.avcLevel()
    if (level === 2) return '系统报告 AVC 硬编支持 1280×720 / 30 fps。未执行编码。'
    if (level === 1) return '系统报告 AVC 硬编能力，未确认支持 720p30。未执行编码。'
    return '没有取得 AVC 硬编能力描述。未执行编码。'
  } catch {
    return 'AVC 硬编能力查询失败。未执行编码。'
  }
}
