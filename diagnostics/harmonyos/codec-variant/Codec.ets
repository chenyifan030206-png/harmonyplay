import hpcodec from 'libhpcodec.so'

export function codecDeclaration(): string {
  try {
    if (!canIUse('SystemCapability.Multimedia.Media.CodecBase')) return 'NOT_DECLARED'
    const level: number = hpcodec.avcLevel()
    if (level === 2) return 'AVC_HW_720P30_DECLARED'
    if (level === 1) return 'AVC_HW_DECLARED'
    return 'NO_DESCRIPTOR'
  } catch { return 'QUERY_ERROR' }
}
export function codecSummary(): string {
  const code = codecDeclaration()
  if (code === 'AVC_HW_720P30_DECLARED') return '系统声明 AVC 硬编支持 1280×720 / 30 fps，未实际编码。'
  if (code === 'AVC_HW_DECLARED') return '系统声明支持 AVC 硬编，未确认 720p30，未实际编码。'
  return '未取得 AVC 硬编描述，未实际编码。'
}
