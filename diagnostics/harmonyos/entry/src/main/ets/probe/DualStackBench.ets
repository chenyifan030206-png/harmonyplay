import net from '@ohos.net.connection'
import socket from '@ohos.net.socket'
import { BusinessError } from '@ohos.base'
import { bind6, close6, step6 } from 'libhpbench.so'
import { GateRun, mono, Proof } from './GateLog'
import { Link, snapshot, applyProperties } from './WifiHandoff'
import { AddressFact, FamilyGate, LinkSnapshot, validPeer } from './BenchLease'
import { RecordReader } from './Handoff'

const samples: number[] = [0, 2000, 5000, 10000, 20000, 40000, 60000]
const stages: string[] = ['SOURCE', 'ROUTE', 'BIND', 'TCP', 'ACK']
type Update = (info: string, row4: string[], row6: string[], done: boolean) => void

function apiFailure(code: number, fallback: string): string {
  if (code === 201 || code === 2303113) return 'PERMISSION_DENIED'
  if (code === 801) return 'API_UNSUPPORTED'
  if (code === 2303201) return 'TCP_ENETUNREACH'
  if (code === 2303210) return 'TCP_TIMEOUT'
  if (code === 2303211) return 'TCP_REFUSED'
  return fallback
}
function apiDetail(code: number, fallback: string): string {
  if ([201,401,801,2100002,2100003,2101007,2101008,2101022,2303113,2303201,2303210,2303211].includes(code))
    return 'API_' + code
  return fallback
}
function label(result: string): string {
  switch (result) {
    case 'PASS': return '是'
    case 'WAIT': return '等待'
    case 'FAIL': return '否'
    case 'NOT_RUN': return '未测'
    case 'UNSUPPORTED': return '不支持'
    default: return '未知'
  }
}
function handleError(link: Link): string {
  if (link.state === 'MULTIPLE_WIFI') return 'MULTIPLE_WIFI'
  if (link.state === 'NO_WIFI_VISIBLE') return 'WIFI_NOT_VISIBLE'
  return apiFailure(link.apiError, 'ROUTE_UNKNOWN')
}

class Attempt {
  private run: GateRun
  private family: number
  private update: Update
  private active: boolean = true
  private deadline: number = -1
  private timer: number = -1
  private watcher: net.NetConnection | undefined = undefined
  private lease: Link | undefined = undefined
  private frozen: boolean = false
  private tcp: socket.TCPSocket | undefined = undefined
  private nativeOpen: boolean = false
  private rows: string[][] = [['未测','未测','未测','未测','未测'],['未测','未测','未测','未测','未测']]
  private stage: number = 0
  private lastGate: string = ''
  private lastReason: string = 'WIFI_NOT_VISIBLE'

  constructor(family: number, update: Update) {
    this.run = new GateRun(family === 0)
    this.family = family
    this.update = update
  }

  private elapsed(): number { return mono() - this.run.began }
  private live(): boolean {
    if (this.active && this.elapsed() >= (this.family === 0 ? 63500 : 3500)) this.timeout()
    return this.active
  }
  private timeout(): void {
    if (this.family === 0) this.finish('UNKNOWN','SAMPLE_TIMEOUT')
    else if (this.stage < 2 && this.lastGate === '') this.finish('UNKNOWN','SAMPLE_TIMEOUT')
    else this.fail(this.stage < 2 ? this.lastReason : this.stage === 2 ? 'BIND_TIMEOUT' : 'TCP_TIMEOUT')
  }
  private show(info: string, done: boolean = false): void {
    this.update(info, this.rows[0].slice(), this.rows[1].slice(), done)
  }
  private event(family: number, index: number, result: string, code: string, detail: string, kind: string): void {
    const name = (this.family === 0 ? 'CAR_' : 'BENCH_') + stages[index] + '_V' + family
    this.run.add(name, result, code, detail, kind)
    this.rows[family === 4 ? 0 : 1][index] = label(result)
  }
  private passed(index: number, code: string): void {
    this.event(this.family, index, 'PASS', code, 'SOCKET', this.family === 6 ? 'NATIVE_API' : 'ARKTS_API')
    this.stage = index + 1
    this.show(index === 2 ? '已核对本机绑定，正在连接测试端。' : 'TCP 已连接，正在核对回执。')
  }
  finish(result: string, code: string, detail: string = 'NETWORK'): void {
    if (!this.active) return
    this.active = false
    clearTimeout(this.timer)
    clearTimeout(this.deadline)
    if (this.watcher) this.unregister(this.watcher)
    if (this.nativeOpen) {
      try { close6(this.run.generation) } catch { this.run.add('CLOSE','UNKNOWN','CLOSE_FAILED') }
      this.nativeOpen = false
    }
    const tcp = this.tcp
    this.tcp = undefined
    if (tcp) {
      try { tcp.off('message') } catch {}
      try { tcp.off('error') } catch {}
      try { tcp.off('close') } catch {}
      try { tcp.close().catch(() => {}) } catch { this.run.add('CLOSE','UNKNOWN','CLOSE_FAILED') }
    }
    if (this.family === 0) this.run.add('CAR_OBSERVATION', result, code, detail, 'PUBLIC_API')
    else this.event(this.family, this.stage, result, code, detail, result === 'PASS' && this.stage === 4 ?
      'REMOTE_ACK' : this.family === 6 && this.stage >= 2 ? 'NATIVE_API' : 'ARKTS_API')
    const text = code === 'ACK_VERIFIED' ? '测试端已返回匹配回执，仅证明自有台架通信。' :
      code === 'WINDOW_COMPLETE' ? '60 秒只读观察完成，未向车辆发包。' :
      code === 'USER_CANCELLED' ? '已取消。' : code === 'BACKGROUND' ? '离开前台，已停止。' : '未验证：' + code
    this.show(text, true)
  }
  private fail(code: string, detail: string = 'NETWORK'): void {
    this.finish(code === 'SCOPE_UNSUPPORTED' || code === 'API_UNSUPPORTED' ? 'UNSUPPORTED' :
      code === 'ROUTE_UNKNOWN' || code === 'SOURCE_UNVERIFIED' ? 'UNKNOWN' : 'FAIL', code, detail)
  }
  private unregister(watcher: net.NetConnection): void {
    this.watcher = undefined
    try { watcher.unregister(() => {}) } catch {}
  }

  start(peer: string, port: number, code: string): void {
    if (this.family !== 0 && !validPeer(this.family, peer, port, code)) { this.fail('PEER_REJECTED'); return }
    this.deadline = setTimeout(() => this.timeout(), this.family === 0 ? 63500 : 3500)
    this.run.add('NETWORK_REQUEST', 'WAIT', this.family === 0 ? 'SEQUENTIAL_NOT_SAME_LEASE' : 'USER_CONFIRMED',
      this.family === 0 ? 'READ_ONLY' : 'OWN_BENCH', 'USER_ACTION')
    try {
      const watch = net.createNetConnection({netCapabilities: {bearerTypes:[net.NetBearType.BEARER_WIFI]}})
      watch.register((err: BusinessError) => {
        if (err) {
          if (this.live()) this.fail(apiFailure(err.code,'WATCH_FAILED'), apiDetail(err.code,'NETWORK'))
          return
        }
        if (!this.live()) { this.unregister(watch); return }
        this.watcher = watch
        try {
          watch.on('netLost', (h: net.NetHandle) => {
            if (this.live() && this.lease?.handle?.netId === h.netId) this.fail('NETWORK_CHANGED')
          })
          watch.on('netAvailable', (h: net.NetHandle) => {
            if (this.live() && this.lease && this.lease.handle?.netId !== h.netId) this.fail('NETWORK_CHANGED')
          })
          watch.on('netConnectionPropertiesChange', (data: net.NetConnectionPropertyInfo) => {
            if (!this.live() || !this.lease || this.lease.handle?.netId !== data.netHandle.netId) return
            try {
              const current = new Link()
              applyProperties(current, data.netHandle, data.connectionProperties)
              if (!this.matches(current)) this.fail('NETWORK_CHANGED')
            } catch { this.fail('ROUTE_UNKNOWN') }
          })
          if (this.family === 0) this.observe(0)
          else this.tryBench(peer, port, code)
        } catch (e) { this.fail(apiFailure((e as BusinessError).code,'WATCH_FAILED')) }
      })
    } catch (e) { this.fail(apiFailure((e as BusinessError).code,'WATCH_FAILED')) }
  }

  private matches(link: Link): boolean {
    const lease = this.lease
    if (!link.handle || link.handle.netId <= 0 || !link.iface) return false
    if (!lease) return true
    return this.frozen ? lease.same(link, this.family) :
      lease.handle?.netId === link.handle.netId && lease.iface === link.iface
  }
  private async read(): Promise<LinkSnapshot | undefined> {
    const link = await snapshot()
    if (!this.live()) return undefined
    if (!this.matches(link) || !link.handle) {
      this.fail(this.lease && link.state !== 'NETWORK_READ_ERROR' ? 'NETWORK_CHANGED' : handleError(link),
        apiDetail(link.apiError,'NETWORK'))
      return undefined
    }
    if (!this.frozen) this.lease = link
    const addrs = link.addresses.map((a: net.LinkAddress) => new AddressFact(a.address.address, a.prefixLength))
    return new LinkSnapshot(this.run.id, this.run.generation, link.handle.netId, link.iface, addrs,
      link.routes, link.gateways, mono())
  }
  private report(family: number, gate: FamilyGate, detail: string): void {
    const pending = this.family === 0 ? 'FAIL' : 'WAIT'
    this.event(family,0,gate.source === 'SOURCE_PRESENT' ? 'PASS' : pending,gate.source,detail,'ARKTS_API')
    this.event(family,1,gate.route === 'ON_LINK' ? 'PASS' : gate.route === 'ROUTE_UNKNOWN' ? 'UNKNOWN' : pending,
      gate.route,detail,'ARKTS_API')
  }
  private async observe(i: number): Promise<void> {
    try {
      const link = await this.read()
      if (!link || !this.live()) return
      const detail = 'SAMPLE_' + samples[i] / 1000 + 'S'
      this.report(4,link.statusV4('', ''),detail)
      this.report(6,link.statusV6(''),detail)
      this.show('前台只读采样 ' + (i+1) + '/7 · 实际 ' + this.elapsed() + ' ms · 仅观察链路本地 IPv6')
      if (i === samples.length - 1) {
        this.run.add('CAR_REMOTE','UNKNOWN','NO_PEER_DISCOVERY','READ_ONLY','PUBLIC_API')
        this.finish('PASS','WINDOW_COMPLETE')
      } else this.timer = setTimeout(() => { if (this.live()) this.observe(i+1) }, Math.max(0,samples[i+1]-this.elapsed()))
    } catch { this.fail('ROUTE_UNKNOWN') }
  }

  private async tryBench(peer: string, port: number, code: string): Promise<void> {
    try {
      const link = await this.read()
      if (!link || !this.live()) return
      const gate = this.family === 4 ? link.statusV4(peer, code) : link.statusV6(peer)
      const signal = gate.source + '/' + gate.route
      if (signal !== this.lastGate) {
        this.lastGate = signal
        this.report(this.family,gate,this.family === 4 ? 'PRIVATE_V4' : peer.toLowerCase().startsWith('fe') ? 'LINK_LOCAL' : 'ULA')
      }
      if (!gate.ready()) {
        this.stage = gate.source === 'SOURCE_PRESENT' ? 1 : 0
        this.lastReason = this.stage === 1 ? gate.route : gate.source
        if (['PEER_REJECTED','MULTIPLE_SOURCES','SCOPE_MISMATCH'].includes(gate.source)) {
          this.fail(gate.source); return
        }
        if (this.elapsed() >= 2200) { this.fail(this.lastReason); return }
        this.show('等待同一 Wi-Fi 的地址或直连路由：' + this.lastReason)
        this.timer = setTimeout(() => { if (this.live()) this.tryBench(peer, port, code) }, 180)
        return
      }
      this.stage = 2
      this.frozen = true
      const proof = new Proof(code)
      if (!this.live()) return
      if (this.family === 4) await this.open4(gate.local, peer, port, proof)
      else {
        const state = bind6(this.run.generation, link.netId, link.interfaceName, gate.local, peer, port,
          proof.request, proof.expected)
        this.nativeOpen = state === 'BOUND'
        if (!this.live()) return
        if (!this.nativeOpen) { this.fail(state); return }
        this.passed(2,'NETWORK_BOUND')
        await this.advance6(true)
      }
    } catch (err) {
      const n = (err as BusinessError).code
      this.fail(apiFailure(n,'SOCKET_ERROR'),apiDetail(n,'SOCKET'))
    }
  }

  private async advance6(recheck: boolean): Promise<void> {
    try {
      if (!this.live() || (recheck && !await this.read()) || !this.live()) return
      const state = step6(this.run.generation)
      if (!this.live()) return
      if (state === 'CONNECTED') {
        this.passed(3,'TCP_CONNECTED')
        await this.advance6(true)
      } else if (state === 'ACK') {
        if (this.stage === 4 && await this.read() && this.live()) this.finish('PASS','ACK_VERIFIED','NONCE_DIGEST')
      } else if (state === 'WAIT') {
        this.timer = setTimeout(() => { this.advance6(false) }, 20)
      } else this.fail(state)
    } catch { this.fail('SOCKET_ERROR') }
  }

  private async open4(local: string, peer: string, port: number, proof: Proof): Promise<void> {
    const handle = this.lease?.handle
    if (!handle || !this.live()) return
    const tcp = socket.constructTCPSocketInstance()
    this.tcp = tcp
    await tcp.bind({ address: local, port: 0, family: 1 })
    if (!this.live()) return
    await handle.bindSocket(tcp)
    if (!this.live()) return
    const origin = await tcp.getLocalAddress()
    if (!this.live()) return
    if (origin.address !== local || (origin.port ?? 0) < 1) { this.fail('ADDRESS_BIND_FAILED'); return }
    if (!await this.read() || !this.live()) return
    this.passed(2,'NETWORK_BOUND')
    const reader = new RecordReader(proof.expected)
    let sent = false
    let sending = false
    let matched = false
    let verifying = false
    const complete = async (): Promise<void> => {
      if (!this.live() || !sent || !matched || verifying) return
      verifying = true
      if (await this.read() && this.live()) this.finish('PASS','ACK_VERIFIED','NONCE_DIGEST')
    }
    tcp.on('message', (msg: socket.SocketMessageInfo) => {
      if (!this.live()) return
      if (!sending || matched) { this.fail('BENCH_ACK_MISMATCH'); return }
      const match = reader.feed(msg.message)
      if (match < 0) { this.fail('BENCH_ACK_MISMATCH'); return }
      if (match === 1) { matched = true; complete().catch(() => this.fail('ROUTE_UNKNOWN')) }
    })
    tcp.on('close', () => { if (this.live() && !matched) this.fail('TCP_CLOSED') })
    tcp.on('error', (e: BusinessError) => {
      if (this.live()) this.fail(apiFailure(e.code,'SOCKET_ERROR'),apiDetail(e.code,'SOCKET'))
    })
    await tcp.connect({ address: { address: peer, port: port, family: 1 }, timeout: Math.max(1,3500-this.elapsed()) })
    if (!this.live()) return
    const remote = await tcp.getRemoteAddress()
    if (!this.live()) return
    if (remote.address !== peer || remote.port !== port) { this.fail('PEER_REJECTED'); return }
    this.passed(3,'TCP_CONNECTED')
    if (!await this.read() || !this.live()) return
    sending = true
    await tcp.send({ data: proof.request })
    sent = true
    await complete()
  }
}

class DualBench {
  private current: Attempt | undefined = undefined
  private visible: boolean = false
  foreground(): void { this.visible = true }
  background(): void { this.visible = false; this.current?.finish('NOT_RUN','BACKGROUND') }
  cancel(): void { this.current?.finish('NOT_RUN','USER_CANCELLED') }
  start(family: number, confirmed: boolean, ip: string, port: number, code: string, update: Update): void {
    if (this.current) return
    if (!this.visible || !confirmed) { update('需在前台确认当前网络与用途。',[],[],true); return }
    try {
      const current = new Attempt(family, (info: string, a: string[], b: string[], done: boolean) => {
        if (done) this.current = undefined
        update(info,a,b,done)
      })
      this.current = current
      current.start(ip,port,code)
    } catch {
      this.cancel()
      update('系统计时或安全随机数不可用，未执行。',[],[],true)
    }
  }
}
export const dualBench: DualBench = new DualBench()
