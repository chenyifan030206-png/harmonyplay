export const begin: (generation:number) => boolean
export const end: (generation:number) => void
export const ingest: (generation:number, chunk:ArrayBuffer) => ArrayBuffer
export const inspectWifi: (netId:number) => Promise<number>
