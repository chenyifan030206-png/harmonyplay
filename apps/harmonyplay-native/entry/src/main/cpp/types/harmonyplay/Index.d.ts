export const begin: (generation:number) => boolean
export const end: (generation:number) => void
export const ingest: (generation:number, chunk:ArrayBuffer) => ArrayBuffer
export const inspectWifi: (netId:number) => Promise<number>

export const credentials: (generation:number,target:string,profile:string) => string[]
export const runSession: (generation:number,net:number,iface:string,mode:number) => boolean
export const pollSession: (generation:number,player:number) => number
export const authStart: (generation:number,target:string,profile:string,local:string,code:string,dir:string) => boolean
export const authStep: (generation:number,chunk:ArrayBuffer) => ArrayBuffer
