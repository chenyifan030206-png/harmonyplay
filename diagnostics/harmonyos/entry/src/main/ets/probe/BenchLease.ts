import { eligibleLocal, eligiblePeer } from './Handoff'
import { ipv6Parts, samePrefix, linkLocal, LinkFamily, onLinkV4, RouteSample } from './LinkFamily'

export class AddressFact {
  readonly family: number
  readonly prefixLength: number
  readonly address: string
  readonly scope: string
  constructor(raw: string, bits: number) {
    const split = raw.split('%')
    this.family = raw.includes(':') ? 6 : 4
    this.address = split[0]
    this.prefixLength = bits
    this.scope = split.length === 1 ? '' : split.length === 2 && split[1].length > 0 ? split[1] : '!'
  }
}

export class FamilyGate {
  source: string = 'SOURCE_MISSING'
  route: string = 'ROUTE_UNKNOWN'
  local: string = ''
  ready(): boolean { return this.source === 'SOURCE_PRESENT' && this.route === 'ON_LINK' }
}

function ula(a: number[]): boolean {
  return a.length === 8 && (a[0] & 0xfe00) === 0xfc00
}

export function validPeer(family: number, ip: string, port: number, code: string): boolean {
  if (!Number.isInteger(port) || port < 1024 || port > 65535 || code.length !== 8 || !/^[0-9]{8}$/.test(code) ||
    ip.includes('%') || ip.length > 39) return false
  if (family === 4) return eligibleLocal(ip, 8)
  const p = ipv6Parts(ip)
  return family === 6 && (linkLocal(p) || ula(p)) && p.slice(4).some((v: number) => v !== 0)
}

// Never serialized. A ULA cannot fill a missing link-local source.
export class LinkSnapshot {
  runId: string
  generation: number
  netId: number
  interfaceName: string
  addresses: AddressFact[]
  routes: RouteSample[]
  gateways: string[]
  observedAtMonoMs: number
  constructor(id: string, generation: number, netId: number, iface: string, addresses: AddressFact[],
    routes: RouteSample[], gateways: string[], at: number) {
    this.runId = id
    this.generation = generation
    this.netId = netId
    this.interfaceName = iface
    this.addresses = addresses
    this.routes = routes
    this.gateways = gateways
    this.observedAtMonoMs = at
  }
  statusV4(peer: string, code: string): FamilyGate {
    const out = new FamilyGate()
    const sources = this.addresses.filter((a: AddressFact) => a.family === 4 && a.scope === '' &&
      eligibleLocal(a.address, a.prefixLength))
    if (sources.length === 1) {
      out.local = sources[0].address
      out.source = 'SOURCE_PRESENT'
      if (peer && !eligiblePeer(peer, out.local, sources[0].prefixLength, this.gateways, code)) out.source = 'PEER_REJECTED'
    } else if (sources.length > 1) out.source = 'MULTIPLE_SOURCES'
    if (this.interfaceName.length === 0 || this.routes.length === 0) return out
    const target = peer || out.local
    if (target) out.route = onLinkV4(target, this.interfaceName, this.routes) ? 'ON_LINK' : 'ROUTE_MISSING'
    return out
  }
  statusV6(peer: string): FamilyGate {
    const out = new FamilyGate()
    const dst = ipv6Parts(peer)
    const ll = !peer || linkLocal(dst)
    const addrs = this.addresses.filter((a: AddressFact) => a.family === 6)
    const facts = new LinkFamily(this.interfaceName,
      addrs.map((a: AddressFact) => a.address + (a.scope ? '%' + a.scope : '')), this.routes)
    const sources = addrs.filter((a: AddressFact) => {
      const addr = ipv6Parts(a.address)
      return (ll ? linkLocal(addr) : ula(addr)) && (a.scope === '' || a.scope === this.interfaceName) &&
        a.prefixLength >= 10 && a.prefixLength <= 128 && (!peer || samePrefix(addr, dst, a.prefixLength))
    })
    if (sources.length === 1) {
      out.local = sources[0].address
      out.source = 'SOURCE_PRESENT'
    } else if (sources.length > 1) out.source = 'MULTIPLE_SOURCES'
    else if (ll && facts.localSource === 'V6_LL_SOURCE_WRONG_SCOPE') out.source = 'SCOPE_MISMATCH'
    if (peer && ((!ll && !ula(dst)) || peer.includes('%') ||
      addrs.some((a: AddressFact) => samePrefix(ipv6Parts(a.address), dst, 128)) ||
      this.gateways.some((g: string) => samePrefix(ipv6Parts(g), dst, 128)))) out.source = 'PEER_REJECTED'
    if (this.interfaceName.length === 0 || this.routes.length === 0) return out
    const target = peer ? dst : ipv6Parts(out.local)
    let best = 0
    let veto = false
    for (const r of this.routes) {
      if (r.family !== 6 || r.iface !== this.interfaceName || r.bits < 10 || r.bits < best ||
        !samePrefix(ipv6Parts(r.address), target, r.bits)) continue
      if (r.bits > best) { best = r.bits; veto = false }
      if (r.excluded || r.viaGateway || (r.address.includes('%') && r.address.split('%')[1] !== this.interfaceName)) veto = true
    }
    out.route = best > 0 && !veto ? 'ON_LINK' : 'ROUTE_MISSING'
    if (!peer && !out.local && facts.onLinkRoute === 'V6_LL_ONLINK_ROUTE_SEEN') out.route = 'ON_LINK'
    if (ll && peer && out.source === 'SOURCE_PRESENT' && facts.peerRoute(peer, true) !== 'ELIGIBLE_NOT_CONNECTED')
      out.route = 'ROUTE_MISSING'
    return out
  }
}
