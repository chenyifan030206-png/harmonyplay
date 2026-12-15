// The optional SDK-native build substitutes a real OH_AVCapability query for this base check.
export function codecSummary(): string {
  try {
    return canIUse('SystemCapability.Multimedia.Media.CodecBase') ?
      '系统声明 CodecBase。此基础包未查询 AVC 硬编，未执行编码。' :
      '未声明 CodecBase，未执行硬件编码。'
  } catch {
    return '无法查询 CodecBase。未执行硬件编码。'
  }
}

export function codecDeclaration(): string { return 'NOT_QUERIED' }
