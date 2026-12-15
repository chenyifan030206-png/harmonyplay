// Local-only transport experiment. No platform identifiers in the report.
export const PEER_PORT: number = 32104

function privateV4(ip: string): number {
  const parts = ip.split('.')
  if (parts.length !== 4) return -1
  let value = 0
  for (const part of parts) {
    const n = Number(part)
    if (!Number.isInteger(n) || n < 0 || n > 255 || n.toString() !== part) return -1
    value = value * 256 + n
  }
  const first = Number(parts[0])
  const second = Number(parts[1])
  return first === 10 || (first === 172 && second >= 16 && second <= 31) ||
    (first === 192 && second === 168) ? value : -1
}

export function eligibleLocal(ip: string, bits: number): boolean {
  const n = privateV4(ip)
  if (n < 0 || !Number.isInteger(bits) || bits < 8 || bits > 30) return false
  const span = Math.pow(2, 32 - bits)
  return n % span !== 0 && n % span !== span - 1
}

export function eligiblePeer(ip: string, local: string, bits: number, gateways: string[], code: string): boolean {
  if (!eligibleLocal(local, bits) || !eligibleLocal(ip, bits) || ip === local || gateways.includes(ip)) return false
  const span = Math.pow(2, 32 - bits)
  if (Math.floor(privateV4(local) / span) !== Math.floor(privateV4(ip) / span)) return false
  if (code.length !== 8) return false
  for (let i = 0; i < code.length; i++) {
    if (code.charCodeAt(i) < 48 || code.charCodeAt(i) > 57) return false
  }
  return true
}

// Fixed-length TCP records. Never accept a banner as a frame receipt.
export class RecordReader {
  private size: number = 0
  private expected: string
  constructor(expected: string) { this.expected = expected }
  feed(bytes: ArrayBuffer): number {
    if (bytes.byteLength > this.expected.length - this.size) return -1
    const next = new Uint8Array(bytes)
    for (let i = 0; i < next.length; i++) {
      if (next[i] !== this.expected.charCodeAt(this.size)) return -1
      this.size++
    }
    return this.size === this.expected.length ? 1 : 0
  }
}

// One 32 x 12 RGB test image; no camera, microphone, screen capture or saved media.
export function colorBars(): ArrayBuffer {
  const rgb = new Uint8Array([255,255,255,248,211,66,25,212,223,53,182,110,197,70,180,233,73,69,55,88,205,23,44,70])
  const out = new Uint8Array(4 + 32 * 12 * 3)
  out.set([76, 80, 70, 49], 0)
  for (let i = 0; i < 32 * 12; i++) {
    const band = Math.floor((i % 32) / 4)
    for (let c = 0; c < 3; c++) out[4 + 3 * i + c] = rgb[band * 3 + c]
  }
  return out.buffer
}

const allowed: string[] = [
  'START','NO_WIFI_VISIBLE','MULTIPLE_WIFI','NETWORK_READ_ERROR','NO_PRIVATE_V4','MULTIPLE_V4','EMPTY_ADDRESSES','IPV6_ONLY','WIFI_NO_LONGER_VISIBLE',
  'ROUTE_WIFI','ROUTE_CELLULAR','ROUTE_OTHER','ROUTE_NONE','ROUTE_UNKNOWN',
  'WIFI_ADDRESS_SEEN','HANDLE_CHANGED','SAMPLE_TIMEOUT','ADDRESS_BIND_FAILED','WIFI_BIND_FAILED',
  'WIFI_SOCKET_BOUND','ROUTE_CHANGED','CLOSE_FAILED','WINDOW_END','INTERRUPTED','USER_STOP',
  'PEER_REJECTED','TCP_CONNECTED','TCP_FAILED','PEER_MISMATCH','PEER_MATCH',
  'FRAME_WRITE_FAILED','BENCH_FRAME_WRITTEN','BENCH_ACK_MATCH','ACK_MISMATCH','PEER_CLOSED',
  'PEER_TIMEOUT','SOCKET_ERROR','CHECK_FAILED','PEER_ONLINK_PENDING','PEER_ONLINK_READY','PEER_NETWORK_CHANGED',
  'V6_LL_EVIDENCE_UNKNOWN','V6_LL_WAIT_SOURCE','V6_LL_WAIT_SOURCE_SCOPE','V6_LL_WAIT_INTERFACE',
  'V6_LL_WAIT_ROUTE_UNKNOWN','V6_LL_WAIT_ONLINK_ROUTE','V6_LL_LOCAL_CANDIDATE','V6_LL_NETWORK_EPOCH_CHANGED',
  'V6_LL_SAME_NETWORK_READY_LATE','V6_LL_SAME_NETWORK_READINESS_LOST',
  'V6_LL_SOURCE_SEEN','V6_LL_SOURCE_WRONG_SCOPE','V6_LL_SOURCE_NOT_SEEN','V6_OTHER_SOURCE_SEEN',
  'V6_OTHER_SOURCE_NOT_SEEN','V6_LL_ONLINK_ROUTE_SEEN','V6_LL_ONLINK_ROUTE_NOT_SEEN','V6_LL_ROUTE_UNKNOWN'
]
export class HandoffLog {
  private records: string[] = []
  private last: string = ''
  private start: number = Date.now()
  private mode: string
  private limited: boolean = false
  constructor(peer: boolean) { this.mode = peer ? 'OWN_LAN_PEER' : 'PHONE_OBSERVE' }
  add(code: string): void {
    if (!allowed.includes(code) || code === this.last) return
    this.last = code
    const seconds = Math.max(0, Math.min(60, Math.floor((Date.now() - this.start) / 1000)))
    if (this.records.length >= 80) { this.records.splice(1, 1); this.limited = true }
    this.records.push(seconds.toString() + 's:' + code)
  }
  summary(): string {
    if (this.mode !== 'PHONE_OBSERVE') return ''
    const saw = (code: string): boolean => this.records.some((v: string) => v.endsWith(':' + code))
    if (saw('WIFI_NO_LONGER_VISIBLE') || saw('HANDLE_CHANGED') || saw('ROUTE_CHANGED')) {
      return '观察中 Wi-Fi 可见性、句柄或地址有变化。可对照原应用同一轮的入网与丢失记录。'
    }
    if (saw('V6_LL_SAME_NETWORK_READINESS_LOST')) {
      return '同一 Wi-Fi 的 IPv6 链路本地条件后来消失。需按记录核对发生时间。'
    }
    if (saw('V6_LL_SAME_NETWORK_READY_LATE')) {
      return '同一 Wi-Fi 后来补齐 IPv6 链路本地条件；未验证目标或实际可达性。'
    }
    if (saw('WIFI_SOCKET_BOUND') && saw('V6_LL_WAIT_SOURCE') && !saw('V6_LL_LOCAL_CANDIDATE')) {
      return 'IPv4 套接字可绑定，但本轮未见 IPv6 链路本地源地址；不能用此前者证明 IPv6 端点可达。'
    }
    if (saw('WIFI_SOCKET_BOUND')) {
      return '本轮有 Wi-Fi 套接字绑定成功。还需原应用的入网日志，才能判断它请求的网络是否相同。'
    }
    if (saw('WIFI_BIND_FAILED') || saw('ADDRESS_BIND_FAILED')) {
      return '读取到了私网地址，但本机绑定失败。可在自家网络做一次离车对照。'
    }
    if (saw('EMPTY_ADDRESSES') || saw('NO_PRIVATE_V4') || saw('IPV6_ONLY')) {
      return '可见 Wi-Fi，但未取得适合本测试的私网 IPv4；请保留原应用的地址分配提示。'
    }
    if (saw('NO_WIFI_VISIBLE') && !saw('NETWORK_READ_ERROR')) {
      return '未见可供本应用使用的 Wi-Fi。其他应用的专用网络可能不可见。'
    }
    return '本轮采样不足以确定切网结果，查看下方事件记录。'
  }
  preview(env: string, prompt: string, codec: string): string {
    if (env !== 'PHONE' && env !== 'EMULATOR') throw new Error('SELECT_ENVIRONMENT')
    const shown = ['NOT_SEEN','ACCEPTED','DECLINED','PENDING'].includes(prompt) ? prompt : 'UNKNOWN'
    const avc = ['NOT_DECLARED','AVC_HW_720P30_DECLARED','AVC_HW_DECLARED','NO_DESCRIPTOR','QUERY_ERROR'].includes(codec) ?
      codec : 'NOT_QUERIED'
    return JSON.stringify(new HandoffReport(env, this.mode, this.records, this.limited, shown, avc), null, 2)
  }
}
class HandoffReport {
  schema: string = 'linkprobe.handoff.1'
  build: number = 206
  environmentDeclared: string
  mode: string
  events: string[]
  truncated: boolean
  manualSystemWifiPrompt: string
  codecDeclaration: string
  encoderOutput: string = 'UNTESTED'
  targetIdentity: string = 'UNVERIFIED'
  carPlaySession: string = 'UNTESTED'
  constructor(env: string, mode: string, events: string[], truncated: boolean, prompt: string, codec: string) {
    this.environmentDeclared = env
    this.mode = mode
    this.events = events
    this.truncated = truncated
    this.manualSystemWifiPrompt = mode === 'PHONE_OBSERVE' ? prompt : 'NOT_APPLICABLE'
    this.codecDeclaration = codec
  }
}
