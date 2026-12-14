import deviceInfo from '@ohos.deviceInfo'
import access from '@ohos.bluetooth.access'
import bt from '@ohos.bluetooth.connection'
import net from '@ohos.net.connection'
import socket from '@ohos.net.socket'
import { abilityAccessCtrl, common } from '@kit.AbilityKit'
import { Findings, Outcome, isLocalEcho, visible, discoveryCode } from './Observations'

export function systemSummary(): string {
  try {
    const reported = deviceInfo.distributionOSVersion
    const version = reported.length > 0 ? reported : deviceInfo.osFullName
    return '系统版本 ' + version + ' · API ' + deviceInfo.sdkApiVersion + '\nABI ' + (deviceInfo.abiList || '未报告')
  } catch {
    return '系统版本或 ABI 未能读取'
  }
}

export async function radio(ctx: common.UIAbilityContext, f: Findings): Promise<string> {
  f.radioState = 'UNKNOWN'
  f.discoveryState = 'UNKNOWN'
  f.radio = Outcome.Untested
  f.discoverability = Outcome.Untested
  if (!canIUse('SystemCapability.Communication.Bluetooth.Core')) {
    f.radio = Outcome.Unavailable
    f.discoverability = Outcome.Unavailable
    return '本环境未声明蓝牙系统能力'
  }
  try {
    const auth = await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(ctx,
      ['ohos.permission.ACCESS_BLUETOOTH'])
    if (auth.authResults[0] !== 0) {
      f.radio = Outcome.Permission
      f.discoverability = Outcome.Permission
      return '未授权，未检查蓝牙'
    }
    const state = access.getState()
    f.radio = Outcome.Authorized
    f.radioState = state === access.BluetoothState.STATE_OFF ? 'OFF' :
      state === access.BluetoothState.STATE_BLE_ON ? 'BLE_ONLY' :
      state === access.BluetoothState.STATE_ON ? 'CLASSIC_ON' : 'TRANSITION'
    if (state === access.BluetoothState.STATE_OFF) return '蓝牙已关闭，未检查可发现性'
    if (state === access.BluetoothState.STATE_BLE_ON) return '仅低功耗蓝牙，未检查可发现性'
    if (state !== access.BluetoothState.STATE_ON) return '经典蓝牙未就绪，请稍后重试'
    const mode = bt.getBluetoothScanMode()
    f.discoveryState = discoveryCode(mode)
    const label = visible(mode)
    f.discoverability = Outcome.Authorized
    return '经典蓝牙已开启 · ' + label
  } catch {
    return f.radio === Outcome.Authorized ? '经典蓝牙已开启，可发现性查询失败' : '蓝牙状态查询失败'
  }
}

export async function wifi(f: Findings): Promise<string> {
  f.wifiState = 'UNKNOWN'
  if (!canIUse('SystemCapability.Communication.NetManager.Core')) {
    f.wifi = Outcome.Unavailable
    return '系统未声明网络信息查询能力'
  }
  f.wifi = Outcome.Untested
  try {
    const handles = await net.getAllNets()
    let failed = false
    for (const h of handles) {
      try {
        const capabilities = await net.getNetCapabilities(h)
        if (capabilities.bearerTypes.includes(net.NetBearType.BEARER_WIFI)) {
          f.wifiState = 'SEEN'
          f.wifi = Outcome.Public
          return '检测到 Wi-Fi 网络，未验证车机链路'
        }
      } catch { failed = true }
    }
    if (failed) return '部分网络不可读取，Wi-Fi 状态不确定'
    f.wifi = Outcome.Public
    f.wifiState = 'NOT_SEEN'
    return '应用当前未见 Wi-Fi 网络'
  } catch {
    return '网络状态查询失败'
  }
}

// Bind a single ephemeral loopback socket; require a matching receive callback, not just send().
async function exchange(udp: socket.UDPSocket): Promise<boolean> {
  let port = 0
  try {
    await udp.bind({ address: '127.0.0.1', family: 1, port: 0 })
    const bound = await udp.getLocalAddress()
    port = bound.port ?? 0
    if (bound.address !== '127.0.0.1' || port < 1 || port > 65535) return false
  } catch {
    return false
  }
  return new Promise<boolean>((resolve) => {
    udp.on('message', (msg: socket.SocketMessageInfo) => {
      if (isLocalEcho(msg.message, msg.remoteInfo.address, msg.remoteInfo.port, port)) resolve(true)
    })
    udp.on('error', () => { resolve(false) })
    const data = new Uint8Array([72, 80, 2, 0])
    udp.send({ data: data.buffer, address: { address: '127.0.0.1', family: 1, port: port } })
      .catch(() => { resolve(false) })
  })
}
export async function loopback(f: Findings): Promise<string> {
  if (!canIUse('SystemCapability.Communication.NetStack')) {
    f.loopback = Outcome.Unavailable
    return '系统未声明网络套接字能力'
  }
  f.loopback = Outcome.Untested
  let udp: socket.UDPSocket | undefined = undefined
  let timer = -1
  let ok = false
  try {
    udp = socket.constructUDPSocketInstance()
    const timeout = new Promise<boolean>((resolve) => { timer = setTimeout(() => { resolve(false) }, 2000) })
    ok = await Promise.race([exchange(udp), timeout])
  } catch {
    ok = false
  } finally {
    clearTimeout(timer)
    if (udp !== undefined) {
      try { udp.off('message') } catch {}
      try { udp.off('error') } catch {}
      try { await udp.close() } catch { ok = false }
    }
  }
  if (!ok) return 'UDP 本机回环未通过或超时'
  f.loopback = Outcome.Public
  return 'UDP 本机收发匹配，未访问外部网络'
}
