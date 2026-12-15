import net from '@ohos.net.connection'
import socket from '@ohos.net.socket'
import { HandoffLog, eligibleLocal, eligiblePeer, PEER_PORT, RecordReader, colorBars } from './Handoff'

import { LinkFamily, LinkFamilyTracker, RouteSample, PeerRouteLease, onLinkV4 } from './LinkFamily'

class Link {
  handle: net.NetHandle | undefined = undefined
  local: string = ''
  iface: string = ''
  routes: RouteSample[] = []
  family: LinkFamily | undefined = undefined
  bits: number = 0
  gateways: string[] = []
  route: string = 'ROUTE_UNKNOWN'
  state: string = 'NETWORK_READ_ERROR'
  same(other: Link): boolean {
    return this.handle !== undefined && other.handle !== undefined && this.handle.netId === other.handle.netId &&
      this.local === other.local && this.bits === other.bits && this.iface === other.iface && this.state === 'WIFI_ADDRESS_SEEN' &&
      other.state === 'WIFI_ADDRESS_SEEN'
  }
}

async function snapshot(): Promise<Link> {
  const link = new Link()
  try {
    const handles = await net.getAllNets()
    const cellular: number[] = []
    const candidate: net.NetHandle[] = []
    for (const h of handles) {
      const caps = await net.getNetCapabilities(h)
      if (caps.bearerTypes.length !== 1) return link
      if (caps.bearerTypes[0] === net.NetBearType.BEARER_WIFI) candidate.push(h)
      if (caps.bearerTypes[0] === net.NetBearType.BEARER_CELLULAR) cellular.push(h.netId)
    }
    try {
      const current = await net.getDefaultNet()
      if (current.netId === 0) link.route = 'ROUTE_NONE'
      else if (cellular.includes(current.netId)) link.route = 'ROUTE_CELLULAR'
      else if (candidate.some((h: net.NetHandle) => h.netId === current.netId)) link.route = 'ROUTE_WIFI'
      else if (handles.some((h: net.NetHandle) => h.netId === current.netId)) link.route = 'ROUTE_OTHER'
    } catch { link.route = 'ROUTE_UNKNOWN' }
    if (candidate.length !== 1) {
      link.state = candidate.length === 0 ? 'NO_WIFI_VISIBLE' : 'MULTIPLE_WIFI'
      return link
    }
    const h = candidate[0]
    const properties = await net.getConnectionProperties(h)
    link.handle = h
    link.iface = properties.interfaceName ?? ''
    const addresses: string[] = properties.linkAddresses.map((a: net.LinkAddress) => a.address.address)
    const routes: RouteSample[] = properties.routes.map((r: net.RouteInfo) => new RouteSample(
      r.destination.address.address, r.destination.prefixLength, r.interface ?? '', r.hasGateway, r.isExcludedRoute === true))
    link.routes = routes
    link.family = new LinkFamily(link.iface, addresses, routes)
    for (const item of properties.linkAddresses) {
      if (!eligibleLocal(item.address.address, item.prefixLength)) continue
      if (link.local.length > 0) {
        link.state = 'MULTIPLE_V4'
        return link
      }
      link.local = item.address.address
      link.bits = item.prefixLength
    }
    for (const route of properties.routes) {
      if (route.hasGateway) link.gateways.push(route.gateway.address)
    }
    if (link.local.length > 0) link.state = 'WIFI_ADDRESS_SEEN'
    else if (properties.linkAddresses.length === 0) link.state = 'EMPTY_ADDRESSES'
    else if (properties.linkAddresses.every((a: net.LinkAddress) => a.address.address.includes(':'))) link.state = 'IPV6_ONLY'
    else link.state = 'NO_PRIVATE_V4'
  } catch { link.state = 'NETWORK_READ_ERROR' }
  return link
}

function routeText(code: string): string {
  if (code === 'ROUTE_CELLULAR') return '默认走移动数据'
  if (code === 'ROUTE_WIFI') return '默认走 Wi-Fi'
  if (code === 'ROUTE_NONE') return '未见默认网络'
  if (code === 'ROUTE_OTHER') return '默认走其他网络'
  return '默认网络未知'
}

function stateText(code: string): string {
  switch (code) {
    case 'NO_WIFI_VISIBLE': return '应用未见 Wi-Fi'
    case 'MULTIPLE_WIFI': return '同时存在多个 Wi-Fi，未自动选择'
    case 'MULTIPLE_V4': return '存在多个私网地址，未自动选择'
    case 'EMPTY_ADDRESSES': return '可见 Wi-Fi，但系统暂未返回地址'
    case 'IPV6_ONLY': return '只见 IPv6，本测试未绑定 IPv4'
    case 'NO_PRIVATE_V4': return '可见 Wi-Fi，未见适合本测试的私网 IPv4'
    case 'WIFI_SOCKET_BOUND': return '本机套接字已绑定 Wi-Fi，未探测车机'
    case 'ADDRESS_BIND_FAILED': return '本机地址绑定失败'
    case 'WIFI_BIND_FAILED': return '指定 Wi-Fi 绑定失败'
    case 'NETWORK_READ_ERROR': return '网络信息读取不完整'
    case 'ROUTE_CHANGED': return '网络或地址已变化，结果作废'
    case 'PEER_NETWORK_CHANGED': return 'Wi-Fi 句柄或接口变化，未迁移测试套接字'
    case 'PEER_ONLINK_PENDING': return '本窗口内未见通往指定电脑的本接口直连路由'
    case 'PEER_REJECTED': return '请使用自有电脑的同网段私网地址和八位测试码'
    case 'PEER_MISMATCH': return '测试端标记不符，未发送彩条'
    case 'TCP_FAILED': return '电脑 TCP 未接通，请核对同网段、测试端与防火墙'
    case 'PEER_TIMEOUT': return '测试超时，请在电脑上重新启动测试端'
    case 'PEER_CLOSED': return '对方提前结束连接'
    case 'BENCH_ACK_MATCH': return '自有电脑已校验测试彩条并返回回执'
    case 'ACK_MISMATCH': return '测试图回执不符'
    case 'SAMPLE_TIMEOUT': return '读取网络或绑定超时，已结束'
    case 'USER_STOP': return '已停止'
    case 'INTERRUPTED': return '离开前台，测试中断。返回后请重新采样'
    case 'WINDOW_END': return '60 秒观察结束'
    case 'CLOSE_FAILED': return '无法确认套接字正常关闭'
    default: return '本次检查未完成'
  }
}

function familyText(status: string): string {
  switch (status) {
    case 'V6_LL_LOCAL_CANDIDATE': return '本机见 IPv6 链路本地地址和本接口直连路由'
    case 'V6_LL_WAIT_SOURCE': return '该 Wi-Fi 未见 IPv6 链路本地源地址'
    case 'V6_LL_WAIT_SOURCE_SCOPE': return 'IPv6 链路本地地址与本接口范围不符'
    case 'V6_LL_WAIT_INTERFACE': return '未读到 Wi-Fi 接口身份'
    case 'V6_LL_WAIT_ONLINK_ROUTE': return '该 Wi-Fi 未见 IPv6 链路本地直连路由'
    case 'V6_LL_WAIT_ROUTE_UNKNOWN': return '系统未给出足够 IPv6 路由信息'
    default: return 'IPv6 证据未知'
  }
}

class Run {
  readonly log: HandoffLog
  private active: boolean = true
  private until: number
  private previous: Link = new Link()
  private bound: boolean = false
  private route: string = ''
  private state: string = ''
  private familyTracker: LinkFamilyTracker = new LinkFamilyTracker()
  private lastFamilyStatus: string = ''
  private lastSource: string = ''
  private lastRoute: string = ''
  private lastOther: string = ''
  private monitorOnly: boolean
  private channel: socket.TCPSocket | undefined = undefined
  private finish: (info: string) => void
  private delayId: number = -1
  private deadlineId: number = -1
  private began: number = Date.now()
  constructor(peer: boolean, finish: (info: string) => void) {
    this.log = new HandoffLog(peer)
    this.monitorOnly = !peer
    this.finish = finish
    this.until = this.began + (peer ? 8000 : 60000)
    this.log.add('START')
    this.deadlineId = setTimeout(() => { this.end(peer ? 'PEER_TIMEOUT' : 'WINDOW_END') }, peer ? 8000 : 60000)
  }
  live(): boolean {
    return this.active && Date.now() < this.until && Date.now() >= this.began
  }
  private async release(): Promise<void> {
    const tcp = this.channel
    this.channel = undefined
    if (tcp === undefined) return Promise.resolve()
    try { tcp.off('message') } catch {}
    try { tcp.off('close') } catch {}
    try { tcp.off('error') } catch {}
    await tcp.close()
  }
  end(reason: string): void {
    if (!this.active) return
    this.active = false
    clearTimeout(this.deadlineId)
    clearTimeout(this.delayId)
    this.log.add(reason)
    this.release().catch(() => { this.log.add('CLOSE_FAILED') })
    this.finish(stateText(reason))
  }
  private track(link: Link): void {
    if (this.route !== link.route) { this.log.add(link.route); this.route = link.route }
    if (this.state !== link.state) { this.log.add(link.state); this.state = link.state }
    if (this.previous.handle !== undefined && link.handle !== undefined &&
        this.previous.handle.netId !== link.handle.netId) this.log.add('HANDLE_CHANGED')
    if (this.previous.handle !== undefined && link.state === 'NO_WIFI_VISIBLE') this.log.add('WIFI_NO_LONGER_VISIBLE')
    if (this.bound && link.state === 'WIFI_ADDRESS_SEEN' && !this.previous.same(link)) this.log.add('ROUTE_CHANGED')
    if (!this.previous.same(link)) this.bound = false
    if (this.monitorOnly) this.trackFamily(link)
    this.previous = link
  }
  private trackFamily(link: Link): void {
    const facts = link.family
    if (facts === undefined || link.handle === undefined) {
      this.familyTracker.next(0, '', '')
      if (this.lastFamilyStatus !== 'V6_LL_EVIDENCE_UNKNOWN') this.log.add('V6_LL_EVIDENCE_UNKNOWN')
      this.lastFamilyStatus = 'V6_LL_EVIDENCE_UNKNOWN'
      this.lastSource = ''; this.lastRoute = ''; this.lastOther = ''
      return
    }
    const status = facts.status()
    const signal = this.familyTracker.next(link.handle.netId, link.iface, status)
    if (facts.localSource !== this.lastSource) { this.log.add(facts.localSource); this.lastSource = facts.localSource }
    if (facts.onLinkRoute !== this.lastRoute) { this.log.add(facts.onLinkRoute); this.lastRoute = facts.onLinkRoute }
    if (facts.supportingV6 !== this.lastOther) { this.log.add(facts.supportingV6); this.lastOther = facts.supportingV6 }
    if (status !== this.lastFamilyStatus || signal.length > 0) this.log.add(status)
    this.lastFamilyStatus = status
    if (signal.length > 0) this.log.add(signal)
  }

  private async open(link: Link): Promise<string> {
    const handle = link.handle
    if (!this.live() || handle === undefined || link.state !== 'WIFI_ADDRESS_SEEN') return link.state
    const tcp = socket.constructTCPSocketInstance()
    this.channel = tcp
    try {
      await tcp.bind({ address: link.local, port: 0, family: 1 })
      if (!this.live()) return 'INTERRUPTED'
      const local = await tcp.getLocalAddress()
      if (local.address !== link.local || (local.port ?? 0) < 1) return 'ADDRESS_BIND_FAILED'
    } catch { return 'ADDRESS_BIND_FAILED' }
    if (!this.live()) return 'INTERRUPTED'
    try { await handle.bindSocket(tcp) } catch { return 'WIFI_BIND_FAILED' }
    if (!this.live()) return 'INTERRUPTED'
    const latest = await snapshot()
    if (!link.same(latest)) return 'ROUTE_CHANGED'
    return 'WIFI_SOCKET_BOUND'
  }

  async observe(note: (info: string) => void): Promise<void> {
    if (!this.live()) return
    const timeout = setTimeout(() => { this.end('SAMPLE_TIMEOUT') }, 4000)
    try {
      const link = await snapshot()
      if (!this.live()) return
      this.track(link)
      let result = link.state
      if (link.state === 'WIFI_ADDRESS_SEEN') {
        if (!this.bound) {
          result = await this.open(link)
          if (!this.live()) return
          this.log.add(result)
          try { await this.release() } catch { this.end('CLOSE_FAILED'); return }
          this.bound = result === 'WIFI_SOCKET_BOUND'
        } else result = 'WIFI_SOCKET_BOUND'
      }
      if (!this.live()) return
      note(Math.ceil((this.until - Date.now()) / 1000) + ' 秒 · ' + routeText(link.route) + '；' + stateText(result) + '；' + familyText(this.lastFamilyStatus))
      this.delayId = setTimeout(() => { this.observe(note) }, 1000)
    } catch { this.end('CHECK_FAILED') }
    finally { clearTimeout(timeout) }
  }

  private canReachChosenPeer(link: Link, ip: string, code: string): boolean {
    return link.state === 'WIFI_ADDRESS_SEEN' && eligiblePeer(ip, link.local, link.bits, link.gateways, code) &&
      onLinkV4(ip, link.iface, link.routes)
  }

  private async eligible(link: Link, ip: string, code: string): Promise<boolean> {
    const now = await snapshot()
    return this.live() && link.same(now) && this.canReachChosenPeer(now, ip, code)
  }

  async peer(ip: string, code: string): Promise<void> {
    try {
      let link = await snapshot()
      if (!this.live()) return
      this.track(link)
      const handle = link.handle
      if (handle === undefined || link.iface.length === 0) { this.end(link.state); return }
      // Wait for routes on the chosen live network only. Do not restart on a new Wi-Fi.
      const ownership = new PeerRouteLease(handle.netId, link.iface)
      while (!this.canReachChosenPeer(link, ip, code)) {
        if (link.state === 'WIFI_ADDRESS_SEEN' && !eligiblePeer(ip, link.local, link.bits, link.gateways, code)) {
          this.end('PEER_REJECTED'); return
        }
        if (!this.live()) return
        // Preserve enough time for the existing connect/send deadline.
        this.log.add('PEER_ONLINK_PENDING')
        if (Date.now() + 3750 >= this.until) { this.end('PEER_ONLINK_PENDING'); return }
        await new Promise<void>((resolve) => { setTimeout(() => { resolve() }, 250) })
        if (!this.live()) return
        link = await snapshot()
        if (!this.live()) return
        if (!ownership.contains(link.handle?.netId ?? 0, link.iface)) { this.end('PEER_NETWORK_CHANGED'); return }
        this.track(link)
      }
      this.log.add('PEER_ONLINK_READY')
      const bound = await this.open(link)
      if (!this.live()) return
      const tcp = this.channel
      if (bound !== 'WIFI_SOCKET_BOUND' || tcp === undefined) { this.end(bound); return }
      this.log.add(bound)
      if (!await this.eligible(link, ip, code)) { this.end('ROUTE_CHANGED'); return }
      let reader = new RecordReader('LPH1' + code)
      let connected = false
      let hello = false
      let queued = false
      let sending = false
      let written = false
      let ack = false
      let verifying = false
      const complete = async (): Promise<void> => {
        if (!ack || !written || !this.live() || verifying) return
        verifying = true
        if (!await this.eligible(link, ip, code)) { this.end('ROUTE_CHANGED'); return }
        if (this.live()) this.end('BENCH_ACK_MATCH')
      }
      const transmit = async (): Promise<void> => {
        if (!this.live() || !hello || !connected || queued) return
        queued = true
        if (!await this.eligible(link, ip, code)) { this.end('ROUTE_CHANGED'); return }
        if (!this.live()) return
        this.log.add('PEER_MATCH')
        reader = new RecordReader('LPA1' + code)
        sending = true
        try {
          await tcp.send({ data: colorBars() })
          if (!this.live()) return
          written = true
          this.log.add('BENCH_FRAME_WRITTEN')
          complete()
        } catch { this.end('FRAME_WRITE_FAILED') }
      }
      tcp.on('message', (msg: socket.SocketMessageInfo) => {
        if (!this.live()) return
        if ((hello && !sending) || ack) { this.end('ACK_MISMATCH'); return }
        const matched = reader.feed(msg.message)
        if (matched < 0) { this.end(sending ? 'ACK_MISMATCH' : 'PEER_MISMATCH'); return }
        if (matched === 0) return
        if (!sending) { hello = true; transmit() }
        else { ack = true; complete() }
      })
      tcp.on('close', () => { if (!ack) this.end('PEER_CLOSED') })
      tcp.on('error', () => { this.end(connected ? 'SOCKET_ERROR' : 'TCP_FAILED') })
      try {
        await tcp.connect({ address: { address: ip, port: PEER_PORT, family: 1 }, timeout: 3500 })
      } catch { this.end('TCP_FAILED'); return }
      if (!this.live()) return
      const target = await tcp.getRemoteAddress()
      if (target.address !== ip || target.port !== PEER_PORT) { this.end('PEER_MISMATCH'); return }
      if (!this.live()) return
      connected = true
      this.log.add('TCP_CONNECTED')
      await transmit()
    } catch { this.end('CHECK_FAILED') }
  }
}

class Handoff {
  private run: Run | undefined = undefined
  begin(observer: boolean, ip: string, code: string, note: (info: string) => void,
    finish: (info: string, log: HandoffLog) => void): void {
    this.stop(false)
    const current: Run = new Run(!observer, (info: string) => {
      this.run = undefined
      finish(info, current.log)
    })
    this.run = current
    if (observer) current.observe(note)
    else current.peer(ip, code)
  }
  stop(background: boolean): void {
    if (this.run !== undefined) this.run.end(background ? 'INTERRUPTED' : 'USER_STOP')
  }
}
export const handoff: Handoff = new Handoff()
