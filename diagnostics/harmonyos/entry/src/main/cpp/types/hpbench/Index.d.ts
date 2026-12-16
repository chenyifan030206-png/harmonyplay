// No raw socket fd, arbitrary read/write or raw peer bytes are exposed.
export const bind6: (run: number, netId: number, iface: string, local: string, peer: string, port: number, request: string, expected: string) => string
export const step6: (run: number) => string
export const close6: (run: number) => void
