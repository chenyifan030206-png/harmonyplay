// Derived from StarPivot LocalHdc.ets (MIT), see third_party/starpivot/LICENSE.
// No shared credentials, address discovery, general command interface or worker.
import { socket } from '@kit.NetworkKit'
import { util } from '@kit.ArkTS'
import huks from '@ohos.security.huks'
import { mono } from '../diagnostics/GateLog'
const VER = 'Ver: 3.2.0f73c487f8b34a2ba5';
let pbComplete: boolean = false;
const HELLO_AUTH = 'authtype        1               1supportfeatures 29              Ver: 3.2.0f,TCP,win,heartbeat';
interface PbField {
  f: number;
  num: number;
  str: string;
  bin: Uint8Array;
  isBin: boolean;
}

interface TcpReply {
  fields: PbField[];
  raw: string;
  bin: Uint8Array;
  chn: number;
  cmd: number;
}
function sleep(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void) => {
    setTimeout(() => {
      resolve();
    }, ms);
  });
}

// ---------------- protobuf 编解码 ----------------

function varintBytes(v: number): Uint8Array {
  const out: number[] = [];
  let n: number = v;
  while (true) {
    let b: number = n & 0x7F;
    n = n >>> 7;
    if (n !== 0) {
      out.push(b | 0x80);
    } else {
      out.push(b);
      break;
    }
  }
  return new Uint8Array(out);
}

/** 手写 UTF-8 编码，避免依赖 native TextEncoder 的 encodeInto */
function encodeUtf8(text: string): Uint8Array {
  const bytes: number[] = [];
  for (let i = 0; i < text.length; i++) {
    const c: number = text.charCodeAt(i);
    if (c < 0x80) {
      bytes.push(c);
    } else if (c < 0x800) {
      bytes.push(0xC0 | (c >> 6));
      bytes.push(0x80 | (c & 0x3F));
    } else if (c >= 0xD800 && c <= 0xDBFF && i + 1 < text.length) {
      const c2: number = text.charCodeAt(i + 1);
      const pair: number = 0x10000 + (((c & 0x3FF) << 10) | (c2 & 0x3FF));
      bytes.push(0xF0 | (pair >> 18));
      bytes.push(0x80 | ((pair >> 12) & 0x3F));
      bytes.push(0x80 | ((pair >> 6) & 0x3F));
      bytes.push(0x80 | (pair & 0x3F));
      i++;
    } else {
      bytes.push(0xE0 | (c >> 12));
      bytes.push(0x80 | ((c >> 6) & 0x3F));
      bytes.push(0x80 | (c & 0x3F));
    }
  }
  return new Uint8Array(bytes);
}

function pbStr(field: number, text: string): Uint8Array {
  const data: Uint8Array = encodeUtf8(text);
  const head: Uint8Array = varintBytes((field << 3) | 2);
  const len: Uint8Array = varintBytes(data.length);
  const all: Uint8Array = new Uint8Array(head.length + len.length + data.length);
  all.set(head, 0);
  all.set(len, head.length);
  all.set(data, head.length + len.length);
  return all;
}

function pbInt(field: number, v: number): Uint8Array {
  const head: Uint8Array = varintBytes((field << 3) | 0);
  const val: Uint8Array = varintBytes(v);
  const all: Uint8Array = new Uint8Array(head.length + val.length);
  all.set(head, 0);
  all.set(val, head.length);
  return all;
}

function joinBytes(list: Uint8Array[]): Uint8Array {
  let total: number = 0;
  for (let i = 0; i < list.length; i++) {
    total += list[i].length;
  }
  const out: Uint8Array = new Uint8Array(total);
  let off: number = 0;
  for (let i = 0; i < list.length; i++) {
    out.set(list[i], off);
    off += list[i].length;
  }
  return out;
}

function parsePb(buf: Uint8Array, from: number, to: number): PbField[] {
  pbComplete = false;
  const out: PbField[] = [];
  let i: number = from;
  const dec = new util.TextDecoder();
  while (i < to) {
    let key: number = 0;
    let shift: number = 0;
    while (i < to) {
      const b: number = buf[i];
      i++;
      key = key | ((b & 0x7F) << shift);
      shift += 7;
      if ((b & 0x80) === 0) {
        break;
      }
    }
    if (shift>35 || key<8 || (buf[i-1]&128)!==0 || i>=to) return out
    const fn: number = key >> 3;
    const wt: number = key & 7;
    if (wt === 0) {
      let v: number = 0;
      let s2: number = 0;
      while (i < to) {
        const b: number = buf[i];
        i++;
        v = v | ((b & 0x7F) << s2);
        s2 += 7;
        if ((b & 0x80) === 0) {
          break;
        }
      }
      if (s2>35 || (buf[i-1]&128)!==0) return out
      const f: PbField = { f: fn, num: v, str: '', bin: new Uint8Array(0), isBin: false };
      out.push(f);
    } else if (wt === 2) {
      let ln: number = 0;
      let s3: number = 0;
      while (i < to) {
        const b: number = buf[i];
        i++;
        ln = ln | ((b & 0x7F) << s3);
        s3 += 7;
        if ((b & 0x80) === 0) {
          break;
        }
      }
      if (s3>35 || (buf[i-1]&128)!==0 || ln < 0 || i + ln > to) {
        return out;
      }
      const slice: Uint8Array = buf.slice(i, i + ln);
      i += ln;
      let text: string = '';
      try {
        text = dec.decodeToString(slice);
      } catch (e) {
        text = '';
      }
      const printable: boolean = text.length > 0 || ln === 0;
      const f2: PbField = { f: fn, num: 0, str: text, bin: slice, isBin: !printable };
      out.push(f2);
    } else {
      return out;
    }
  }
  if (i >= to) {
    pbComplete = true;
  }
  return out;
}

function fieldStr(fields: PbField[], name: number): string {
  for (let i = 0; i < fields.length; i++) {
    if (fields[i].f === name && !fields[i].isBin) {
      return fields[i].str;
    }
  }
  return '';
}

function fieldNum(fields: PbField[], name: number): number {
  for (let i = 0; i < fields.length; i++) {
    if (fields[i].f === name && !fields[i].isBin) {
      return fields[i].num;
    }
  }
  return -1;
}

/** 去掉控制字符（保留 \n \r \t），避免把 protobuf 包装字节显示出来 */
function cleanText(s: string): string {
  // 快速通道：没有控制字符（base64、普通日志）就直接返回，避免逐字符重建拖慢大输出
  let dirty: boolean = false;
  for (let i = 0; i < s.length; i++) {
    const c: number = s.charCodeAt(i);
    if (c === 9 || c === 10 || c === 13) {
      continue;
    }
    if (c < 32 || c === 127) {
      dirty = true;
      break;
    }
  }
  if (!dirty) {
    return s;
  }
  const codes: number[] = [];
  for (let i = 0; i < s.length; i++) {
    const c: number = s.charCodeAt(i);
    if (c === 9 || c === 10 || c === 13) {
      codes.push(c);
    } else if (c >= 32 && c !== 127) {
      codes.push(c);
    }
  }
  const parts: string[] = [];
  for (let i = 0; i < codes.length; i++) {
    parts.push(String.fromCharCode(codes[i]));
  }
  return parts.join('');
}

/** 从 shell 回复帧里取真正的文本：优先取 protobuf 文本字段，取不到再退回原始载荷 */
function frameText(rep: TcpReply): string {
  let t: string = '';
  if (pbComplete) {
    for (let i = 0; i < rep.fields.length; i++) {
      const f: PbField = rep.fields[i];
      if (!f.isBin && f.str.length > 0) {
        t += f.str;
      }
    }
    // 纯 varint 控制帧（如 0x08 <chn>）不要回落到 raw，否则 chn>=32 时会漏出 ASCII 字符前缀
    if (t.length === 0 && rep.fields.length > 0) {
      return '';
    }
  }
  if (t.length === 0) {
    t = rep.raw;
  }
  return cleanText(t);
}

// ---------------- 帧 ----------------

function buildFrame(cmd: number, payload: Uint8Array, chn: number): Uint8Array {
  const proto: Uint8Array = joinBytes([pbInt(1, chn), pbInt(2, cmd), pbInt(3, 0), pbInt(4, 9)]);
  const head: Uint8Array = new Uint8Array(11);
  head[0] = 0x48;
  head[1] = 0x57;
  head[2] = 0;
  head[3] = 0;
  head[4] = 1;
  head[5] = 0;
  head[6] = proto.length & 0xFF;
  head[7] = (proto.length >> 8) & 0xFF;
  head[8] = 0;
  head[9] = (payload.length >> 8) & 0xFF;
  head[10] = payload.length & 0xFF;
  return joinBytes([head, proto, payload]);
}

function stateMsg(state: number, auth: string, target: string): Uint8Array {
  const parts: Uint8Array[] = [];
  parts.push(pbStr(1, 'OHOS HDC'));
  parts.push(pbInt(2, state));
  parts.push(pbInt(3, state === 0 ? Math.floor(Date.now() / 1000) : 0));
  parts.push(pbStr(4, target));
  parts.push(pbStr(5, auth));
  parts.push(pbStr(6, VER));
  return joinBytes(parts);
}
function bigToPem(der: Uint8Array): string {
  const b64 = new util.Base64Helper();
  const s: string = b64.encodeToStringSync(der);
  let body: string = '';
  for (let i = 0; i < s.length; i += 64) {
    body += s.substring(i, Math.min(i + 64, s.length)) + '\n';
  }
  return '-----BEGIN PUBLIC KEY-----\n' + body + '-----END PUBLIC KEY-----\n';
}
const alias = 'hp.local.net.v1'
const signParams: huks.HuksParam[] = [
  { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_RSA },
  { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_SIGN },
  { tag: huks.HuksTag.HUKS_TAG_DIGEST, value: huks.HuksKeyDigest.HUKS_DIGEST_SHA512 },
  { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_PSS }
]
async function publicKey(): Promise<string> {
  if (!await huks.isKeyItemExist(alias, {})) {
    const params = signParams.slice()
    params.push({tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_RSA_KEY_SIZE_3072})
    await huks.generateKeyItem(alias, { properties: params })
  }
  const key = (await huks.exportKeyItem(alias, {})).outData
  if (!key || key[0] !== 48) throw new Error('HDC_KEY_FORMAT')
  return bigToPem(key)
}
async function signNonce(nonce: string): Promise<string> {
  const params = signParams.slice()
  params.push({ tag: huks.HuksTag.HUKS_TAG_RSA_PSS_SALT_LEN_TYPE,
    value: huks.HuksRsaPssSaltLenType.HUKS_RSA_PSS_SALT_LEN_DIGEST })
  const session = await huks.initSession(alias, {properties: params})
  try {
    const sig = (await huks.finishSession(session.handle, { properties: params, inData: encodeUtf8(nonce) })).outData
    if (!sig || sig.length !== 384) throw new Error('HDC_SIGN')
    return new util.Base64Helper().encodeToStringSync(sig)
  } catch (e) {
    try { await huks.abortSession(session.handle, {}) } catch {}
    throw e as Error
  }
}

export enum GrantState { Unconfigured, PendingUserConsent, Ready, Revoked, Unavailable }
export interface NetworkSnapshot { interfaces: number; linkLocal: boolean }
export interface CapabilityStatus { state: GrantState }
export interface PrivilegeCapabilities {
  status(): Promise<CapabilityStatus>
  readNetworkSnapshot(): Promise<NetworkSnapshot>
  revoke(): Promise<void>
}

class Channel {
  private tcp: socket.TCPSocket = socket.constructTCPSocketInstance()
  private rx: Uint8Array = new Uint8Array(0)
  private closed: boolean = false
  close(): void {
    if (this.closed) return
    this.closed = true
    this.rx = new Uint8Array(0)
    try { this.tcp.close().catch(() => {}) } catch {}
  }
  private async send(bytes: Uint8Array): Promise<void> {
    if (this.closed) throw new Error('HDC_CLOSED')
    await this.tcp.send({data: bytes.slice().buffer as ArrayBuffer})
  }
  private async frame(end: number): Promise<TcpReply> {
    while (mono() < end) {
      const b = this.rx
      if (b.length >= 11) {
        const start = 11 + b[5]*256 + b[6]
        const n = start + b[9]*256 + b[10]
        if (b[0] !== 72 || b[1] !== 87 || start > 1035 || b[7] || b[8]) throw new Error('HDC_FRAME')
        if (b.length >= n) {
          this.rx = b.slice(n)
          const header = parsePb(b, 11, start)
          if (!pbComplete) throw new Error('HDC_FRAME')
          const data = b.slice(start,n)
          const rep: TcpReply = { chn: fieldNum(header,1), cmd: fieldNum(header,2), bin: data,
            raw: new util.TextDecoder().decodeToString(data), fields: parsePb(b,start,n) }
          return rep
        }
      }
      if (this.closed) throw new Error('HDC_CLOSED')
      await sleep(15)
    }
    throw new Error('HDC_TIMEOUT')
  }
  async authorize(port: number): Promise<void> {
    this.tcp.on('message', msg => {
      if (this.closed || this.rx.length + msg.message.byteLength > 98304) { this.close(); return }
      this.rx = joinBytes([this.rx, new Uint8Array(msg.message)])
    })
    this.tcp.on('error', () => this.close())
    this.tcp.on('close', () => this.close())
    await this.tcp.connect({ address: {address:'127.0.0.1', family:1, port:port}, timeout:2500 })
    await this.send(buildFrame(1,stateMsg(0,HELLO_AUTH,'127.0.0.1:' + port),0))
    const hello = await this.frame(mono()+2500)
    if (hello.cmd !== 1 || !/Ver:|authtype|supportfeatures/.test(hello.raw)) throw new Error('HDC_HELLO')
    const pem = await publicKey()
    await this.send(buildFrame(1,stateMsg(3,'HarmonyPlay\x0c'+pem,''),0))
    const end = mono()+40000
    let signed = false
    while (mono() < end) {
      const reply = await this.frame(end)
      if (reply.cmd !== 1 || reply.chn !== 0 || !pbComplete) continue
      const state = fieldNum(reply.fields,2)
      const value = fieldStr(reply.fields,5)
      if ((!signed && state === 4) || /failed|unauth/i.test(value)) throw new Error('HDC_DENIED')
      if (signed && /^SUCCESS(?:\s|$)/.test(value)) return
      if (!signed && state === 2 && /^[\x20-\x7e]{1,1024}$/.test(value)) {
        await this.send(buildFrame(1,stateMsg(2,await signNonce(value),''),0))
        signed = true
      }
    }
    throw new Error('HDC_TIMEOUT')
  }
  async snapshot(): Promise<NetworkSnapshot> {
    await this.send(buildFrame(1001,encodeUtf8('ip addr show && echo HP_NET_DONE'),1))
    const end = mono()+4000
    let text = ''
    while (text.length < 65536) {
      const rep = await this.frame(end)
      if (rep.chn !== 1) continue
      text += frameText(rep)
      if (!text.includes('HP_NET_DONE')) continue
      const rows = text.match(/^[0-9]+:\s+[^:\s]+:/gm)
      if (!rows) break
      return {interfaces:rows.length, linkLocal:/inet6\s+fe[89ab][0-9a-f]:/i.test(text)}
    }
    throw new Error('HDC_OUTPUT')
  }
}

export class LocalHdc implements PrivilegeCapabilities {
  private channel?: Channel
  private grant: GrantState = GrantState.Unconfigured
  private busy: boolean = false
  private revoking: boolean = false
  private reading: boolean = false
  async status(): Promise<CapabilityStatus> { return {state:this.grant} }
  async request(port: number): Promise<NetworkSnapshot> {
    if (this.busy || this.revoking || !Number.isInteger(port) || port < 1024 || port > 65535) throw new Error('HDC_PORT')
    const c = new Channel()
    this.busy = true
    this.channel = c
    this.grant = GrantState.PendingUserConsent
    const deadline = setTimeout(() => c.close(), 52000)
    try {
      await c.authorize(port)
      if (this.channel !== c) throw new Error('HDC_REVOKED')
      this.grant = GrantState.Ready
      return await this.readNetworkSnapshot()
    } catch (e) {
      if (this.channel === c) this.grant = GrantState.Unavailable
      throw e as Error
    } finally {
      clearTimeout(deadline)
      c.close()
      this.channel = undefined
      this.busy = false
      if (this.grant === GrantState.Ready) this.grant = GrantState.Unconfigured
    }
  }
  async readNetworkSnapshot(): Promise<NetworkSnapshot> {
    const c = this.channel
    if (this.reading || !c || this.grant !== GrantState.Ready) throw new Error('HDC_DENIED')
    this.reading=true
    try {
      const info = await c.snapshot()
      if (this.channel !== c) throw new Error('HDC_REVOKED')
      return info
    } finally { this.reading=false }
  }
  cancel(): void {
    this.channel?.close()
    this.channel = undefined
    this.grant = GrantState.Revoked
  }
  async revoke(): Promise<void> {
    if (this.revoking) throw new Error('HDC_BUSY')
    this.revoking = true
    this.cancel()
    try {
      while (this.busy) await sleep(20)
      if (await huks.isKeyItemExist(alias, {})) await huks.deleteKeyItem(alias, {})
    } finally { this.revoking = false }
  }
}
export const hdc = new LocalHdc()
