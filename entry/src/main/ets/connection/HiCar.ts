export type HiCarState = 'CONNECTED' | 'IDLE' | 'UNAVAILABLE' | 'PERMISSION_DENIED' | 'UNKNOWN'

/** Official HiCar service state only; never interpreted as BMW/CarPlay readiness. */
export function hiCarState(status:number, type:number):HiCarState {
  if(type!==0) return 'UNKNOWN'
  if(status===1) return 'CONNECTED'
  if(status===0) return 'IDLE'
  return 'UNKNOWN'
}

export function hiCarError(code:number):HiCarState {
  if(code===801) return 'UNAVAILABLE'
  if(code===201) return 'PERMISSION_DENIED'
  return 'UNKNOWN'
}

export function hiCarMessage(state:HiCarState):string {
  switch(state) {
    case 'CONNECTED': return '系统 HiCar 已连接。请通过车机的 HiCar 入口使用；这不代表 CarPlay 已连接。'
    case 'IDLE': return '系统 HiCar 当前未连接。仅支持 CarPlay 的车机不能直接使用 HiCar。'
    case 'UNAVAILABLE': return '此设备环境未提供 HiCar 状态接口。请在系统的 HUAWEI HiCar 页面查看。'
    case 'PERMISSION_DENIED': return '应用无法读取系统 HiCar 状态。请在系统的 HUAWEI HiCar 页面查看。'
    case 'UNKNOWN': return '暂未读到 HiCar 状态。请在系统的 HUAWEI HiCar 页面查看。'
  }
}
