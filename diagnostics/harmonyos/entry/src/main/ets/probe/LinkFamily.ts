type FamilyStatus = string

export function ipv6Parts(input: string): number[] {
  const raw = input.split('%')[0].toLowerCase()
  if (!raw.includes(':') || !/^[0-9a-f:]+$/.test(raw)) return []
  const halves = raw.split('::')
  if (halves.length > 2) return []
  const a = halves[0].length === 0 ? [] : halves[0].split(':')
  const b = halves.length === 2 && halves[1].length > 0 ? halves[1].split(':') : []
  if (halves.length === 1 && a.length !== 8) return []
  if (halves.length === 2 && a.length + b.length >= 8) return []
  const all = a.concat(b)
  for (const x of all) {
    if (x.length === 0 || x.length > 4) return []
  }
  const result: number[] = []
  for (const x of a) result.push(parseInt(x, 16))
  if (halves.length === 2) for (let z = a.length + b.length; z < 8; z++) result.push(0)
  for (const x of b) result.push(parseInt(x, 16))
  return result
}

export function samePrefix(a: number[], b: number[], bits: number): boolean {
  if (a.length !== 8 || b.length !== 8 || !Number.isInteger(bits) || bits < 10 || bits > 128) return false
  for (let i = 0; i < 8; i++) {
    const used = Math.min(16, bits - i * 16)
    if (used <= 0) return true
    const div = Math.pow(2, 16 - used)
    if (Math.floor(a[i] / div) !== Math.floor(b[i] / div)) return false
  }
  return true
}

export function linkLocal(a: number[]): boolean {
  return a.length === 8 && a[0] >= 0xfe80 && a[0] <= 0xfebf
}

export class RouteSample {
  address: string
  bits: number
  iface: string
  viaGateway: boolean
  excluded: boolean
  readonly family: number
  constructor(address: string, bits: number, iface: string, viaGateway: boolean, excluded: boolean) {
    this.family = address.includes(':') ? 6 : 4
    this.address = address
    this.bits = bits
    this.iface = iface
    this.viaGateway = viaGateway
    this.excluded = excluded
  }
}

export class LinkFamily {
  private usableLocal: number[][] = []
  private routes: RouteSample[]
  private iface: string
  private inOtherScope: boolean = false
  readonly supportingV6: string
  readonly localSource: string
  readonly onLinkRoute: string
  constructor(iface: string, addresses: string[], routes: RouteSample[]) {
    this.iface = iface
    this.routes = routes
    let other = false
    for (const text of addresses) {
      const a = ipv6Parts(text)
      if (a.length !== 8 || a.every((v: number) => v === 0) ||
        (a.slice(0, 7).every((v: number) => v === 0) && a[7] === 1) || a[0] >= 0xff00) continue
      if (linkLocal(a)) {
        const scope = text.split('%')
        if (scope.length === 1 || (scope.length === 2 && scope[1] === iface)) this.usableLocal.push(a)
        else this.inOtherScope = true
      } else other = true
    }
    this.supportingV6 = other ? 'V6_OTHER_SOURCE_SEEN' : 'V6_OTHER_SOURCE_NOT_SEEN'
    this.localSource = this.usableLocal.length > 0 ? 'V6_LL_SOURCE_SEEN' :
      this.inOtherScope ? 'V6_LL_SOURCE_WRONG_SCOPE' : 'V6_LL_SOURCE_NOT_SEEN'
    this.onLinkRoute = this.iface.length === 0 || this.routes.length === 0 ? 'V6_LL_ROUTE_UNKNOWN' :
      this.routes.some((r: RouteSample) => this.wifiRoute(r)) ? 'V6_LL_ONLINK_ROUTE_SEEN' : 'V6_LL_ONLINK_ROUTE_NOT_SEEN'
  }

  private wifiRoute(r: RouteSample): boolean {
    return this.iface.length > 0 && r.iface === this.iface && !r.viaGateway && !r.excluded &&
      Number.isInteger(r.bits) && r.bits >= 10 && r.bits <= 128 && linkLocal(ipv6Parts(r.address))
  }

  status(): FamilyStatus {
    if (this.inOtherScope && this.usableLocal.length === 0) return 'V6_LL_WAIT_SOURCE_SCOPE'
    if (this.usableLocal.length === 0) return 'V6_LL_WAIT_SOURCE'
    if (this.iface.length === 0) return 'V6_LL_WAIT_INTERFACE'
    if (this.onLinkRoute === 'V6_LL_ROUTE_UNKNOWN') return 'V6_LL_WAIT_ROUTE_UNKNOWN'
    if (this.onLinkRoute !== 'V6_LL_ONLINK_ROUTE_SEEN') return 'V6_LL_WAIT_ONLINK_ROUTE'
    // The native app has no trusted CarPlay endpoint. This is local candidate readiness only.
    return 'V6_LL_LOCAL_CANDIDATE'
  }

  // Pure, offline policy: only call with a peer explicitly authorized for this same live network.
  // This never opens a socket, supplies an identity or claims that a peer is reachable.
  peerRoute(peer: string, authorizedSameNetwork: boolean): string {
    if (!authorizedSameNetwork) return 'UNVERIFIED_PEER'
    const dst = ipv6Parts(peer)
    const scope = peer.split('%')
    if (!linkLocal(dst)) return 'NOT_LINK_LOCAL_PEER'
    if (scope.length > 1 && (scope.length !== 2 || scope[1] !== this.iface)) return 'WRONG_PEER_SCOPE'
    const status = this.status()
    if (status !== 'V6_LL_LOCAL_CANDIDATE') return status
    if (this.usableLocal.some((a: number[]) => samePrefix(a, dst, 128))) return 'SELF_ADDRESS'
    if (this.routes.some((r: RouteSample) => r.excluded && r.iface === this.iface &&
      samePrefix(ipv6Parts(r.address), dst, r.bits))) return 'PEER_ROUTE_EXCLUDED'
    if (!this.routes.some((r: RouteSample) => this.wifiRoute(r) && samePrefix(ipv6Parts(r.address), dst, r.bits)))
      return 'NO_MATCHING_ONLINK_ROUTE'
    return 'ELIGIBLE_NOT_CONNECTED'
  }
}

export class LinkFamilyTracker {
  private netId: number = 0
  private iface: string = ''
  private status: string = ''
  next(netId: number, iface: string, status: string): string {
    const wasStatus = this.status
    const wasId = this.netId
    const wasIface = this.iface
    this.netId = netId
    this.iface = iface
    this.status = status
    if (netId <= 0 || iface.length === 0) return ''
    if (wasId !== netId || wasIface !== iface) {
      return wasId > 0 && wasIface.length > 0 ? 'V6_LL_NETWORK_EPOCH_CHANGED' : ''
    }
    if (wasStatus === status) return ''
    if (status === 'V6_LL_LOCAL_CANDIDATE') return 'V6_LL_SAME_NETWORK_READY_LATE'
    if (wasStatus === 'V6_LL_LOCAL_CANDIDATE') return 'V6_LL_SAME_NETWORK_READINESS_LOST'
    return ''
  }
}

// Read only numeric IPv4 prefixes already supplied by the Network Kit.
function ipv4Parts(raw: string): number[] {
  const parts = raw.split('.')
  if (parts.length !== 4) return []
  const result: number[] = []
  for (const s of parts) {
    const i = Number(s)
    if (!Number.isInteger(i) || i < 0 || i > 255 || i.toString() !== s) return []
    result.push(i)
  }
  return result
}

function ipv4Covers(a: number[], b: number[], bits: number): boolean {
  if (a.length !== 4 || b.length !== 4 || !Number.isInteger(bits) || bits < 1 || bits > 32) return false
  for (let i = 0; i < 4; i++) {
    const use = Math.min(8, bits - 8 * i)
    if (use <= 0) return true
    const div = Math.pow(2, 8 - use)
    if (Math.floor(a[i] / div) !== Math.floor(b[i] / div)) return false
  }
  return true
}

export function onLinkV4(ip: string, iface: string, routes: RouteSample[]): boolean {
  const dst = ipv4Parts(ip)
  if (dst.length !== 4 || iface.length === 0) return false
  let best = 0
  let permits = false
  let veto = false
  for (const r of routes) {
    if (r.iface !== iface || !ipv4Covers(dst, ipv4Parts(r.address), r.bits)) continue
    if (r.bits > best) { best = r.bits; permits = false; veto = false }
    if (r.bits !== best) continue
    if (!r.viaGateway && !r.excluded) permits = true
    else veto = true
  }
  return best > 0 && permits && !veto
}

// A lease is invalid on another handle or interface, even if the address looks identical.
export class PeerRouteLease {
  private netId: number
  private iface: string
  constructor(netId: number, iface: string) { this.netId = netId; this.iface = iface }
  contains(netId: number, iface: string): boolean {
    return this.netId > 0 && this.iface.length > 0 && this.netId === netId && this.iface === iface
  }
}
