import { smartMobilityCommon } from '@kit.CarKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { hiCarError, hiCarMessage, hiCarState } from '../connection/HiCar'

/** Read on explicit request. No identifiers, display IDs, or connection data leave the service. */
export function readHiCarStatus():string {
  try {
    const awareness:smartMobilityCommon.SmartMobilityAwareness=smartMobilityCommon.getSmartMobilityAwareness()
    const details:smartMobilityCommon.SmartMobilityInfo=awareness.getSmartMobilityStatus(smartMobilityCommon.SmartMobilityType.HICAR)
    return hiCarMessage(hiCarState(details.status,details.type))
  } catch (e) {
    const error=e as BusinessError
    return hiCarMessage(hiCarError(error?.code ?? 0))
  }
}
