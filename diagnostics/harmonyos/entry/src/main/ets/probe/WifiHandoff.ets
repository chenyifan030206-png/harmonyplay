import { BusinessError } from '@ohos.base'
import net from '@ohos.net.connection'
import { eligibleLocal } from './Handoff'

import { LinkFamily, RouteSample } from './LinkFamily'

export class Link {
  addresses: net.LinkAddress[] = []
  apiError: number = 0
  identity(family: number): string {
    const v6 = family === 6
    const addresses = this.addresses.filter((a: net.LinkAddress) => a.address.address.includes(':') === v6)
      .map((a: net.LinkAddress) => a.address.address + '/' + a.prefixLength).sort()
    const routes = this.routes.filter((r: RouteSample) => r.family === family)
      .map((r: RouteSample) => [r.iface, r.address, r.bits.toString(), String(r.viaGateway), String(r.excluded)].join('/')).sort()
    return [addresses.join(','), routes.join(','), this.gateways.filter((g: string) => g.includes(':') === v6).sort().join(',')].join(';')
  }
  handle: net.NetHandle | undefined = undefined
  local: string = ''
  iface: string = ''
  routes: RouteSample[] = []
  family: LinkFamily | undefined = undefined
  bits: number = 0
  gateways: string[] = []
  route: string = 'ROUTE_UNKNOWN'
  state: string = 'NETWORK_READ_ERROR'
  same(other: Link, family: number = 4): boolean {
    return this.handle !== undefined && other.handle !== undefined && this.handle.netId === other.handle.netId &&
      this.iface.length > 0 && this.iface === other.iface && this.identity(family) === other.identity(family) &&
      (family === 6 || (this.state === 'WIFI_ADDRESS_SEEN' && other.state === 'WIFI_ADDRESS_SEEN'))
  }
}

export async function snapshot(): Promise<Link> {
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
    applyProperties(link, h, properties)
  } catch (err) {
    link.handle = undefined
    link.apiError = (err as BusinessError).code ?? 0
    link.state = 'NETWORK_READ_ERROR'
  }
  return link
}

export function applyProperties(link: Link, h: net.NetHandle, properties: net.ConnectionProperties): void {
  link.addresses = properties.linkAddresses
  link.handle = h
  link.iface = properties.interfaceName ?? ''
  const addresses: string[] = properties.linkAddresses.map((a: net.LinkAddress) => a.address.address)
  const routes: RouteSample[] = properties.routes.map((r: net.RouteInfo) => new RouteSample(
    r.destination.address.address, r.destination.prefixLength, r.interface ?? '', r.hasGateway !== false, r.isExcludedRoute === true))
  link.routes = routes
  for (const route of properties.routes) {
    if (route.hasGateway) link.gateways.push(route.gateway.address)
  }

  link.family = new LinkFamily(link.iface, addresses, routes)
  for (const item of properties.linkAddresses) {
    if (!eligibleLocal(item.address.address, item.prefixLength)) continue
    if (link.local.length > 0) {
      link.state = 'MULTIPLE_V4'
      return
    }
    link.local = item.address.address
    link.bits = item.prefixLength
  }
  if (link.local.length > 0) link.state = 'WIFI_ADDRESS_SEEN'
  else if (properties.linkAddresses.length === 0) link.state = 'EMPTY_ADDRESSES'
  else if (properties.linkAddresses.every((a: net.LinkAddress) => a.address.address.includes(':'))) link.state = 'IPV6_ONLY'
  else link.state = 'NO_PRIVATE_V4'
}
