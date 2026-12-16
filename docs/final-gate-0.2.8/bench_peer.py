#!/usr/bin/env python3
"""Temporary owned-LAN dual-stack ACK server; no wildcard bind or log of requests."""
import argparse
import concurrent.futures
import hashlib
import hmac
import ipaddress
import re
import secrets
import socket
import sys
import time

CAP=128
REQUEST=re.compile(rb"HP028 ([0-9a-f]{32}) ([0-9a-f]{64})\n")
LOCAL_V4=[ipaddress.ip_network(v) for v in
          ("10.0.0.0/8","172.16.0.0/12","192.168.0.0/16","169.254.0.0/16")]
ULA=ipaddress.ip_network("fc00::/7")

def digest(label, nonce, code):
    return hashlib.sha256(b"|".join((label,nonce,code))).hexdigest().encode("ascii")

def reply(message, code):
    m=REQUEST.fullmatch(message)
    if not m or not hmac.compare_digest(m[2],digest(b"HP028",m[1],code)):
        return None
    return b"HP028-ACK "+m[1]+b" "+digest(b"HP028-ACK",m[1],code)+b"\n"

def endpoint(value, family, port):
    ip, marker, zone=value.partition("%")
    address=ipaddress.ip_address(ip)
    if family==socket.AF_INET:
        if address.version!=4 or marker or not any(address in n for n in LOCAL_V4):
            raise ValueError("IPv4 must be explicitly bound to a private or link-local address")
        return (str(address),port)
    if address.version!=6 or not (address.is_link_local or address in ULA):
        raise ValueError("IPv6 must be link-local or ULA")
    if address.is_link_local:
        if not zone: raise ValueError("link-local needs %interface or %index")
        index=int(zone) if zone.isdecimal() else socket.if_nametoindex(zone)
        if index<=0: raise ValueError("invalid scope")
    else:
        if marker: raise ValueError("ULA must not carry a scope")
        index=0
    return (str(address),port,0,index)

def listener(family, value, port):
    addr=endpoint(value,family,port)
    sock=socket.socket(family,socket.SOCK_STREAM)
    try:
        if family==socket.AF_INET6: sock.setsockopt(socket.IPPROTO_IPV6,socket.IPV6_V6ONLY,1)
        sock.bind(addr)
        sock.listen(2)
        return sock
    except BaseException:
        sock.close()
        raise

def receive(conn, deadline):
    data=bytearray()
    while len(data)<CAP and (left:=deadline-time.monotonic())>0:
        conn.settimeout(left)
        part=conn.recv(CAP-len(data))
        if not part: return None
        data.extend(part)
        if b"\n" in data: return bytes(data)
    return None

def serve(sock, code, seconds, limit):
    ends=time.monotonic()+seconds
    seen=set()
    while len(seen)<limit and (left:=ends-time.monotonic())>0:
        sock.settimeout(min(left,0.5))
        try: conn,_=sock.accept()
        except TimeoutError: continue
        with conn:
            deadline=min(ends,time.monotonic()+3.5)
            try:
                data=receive(conn,deadline)
                answer=reply(data,code) if data else None
                nonce=data[6:38] if answer else None
                if answer and nonce not in seen and (left:=deadline-time.monotonic())>0:
                    conn.settimeout(left)
                    conn.sendall(answer)
                    seen.add(nonce)
            except OSError: continue
    return len(seen)

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--ipv4"); p.add_argument("--ipv6")
    p.add_argument("--port",type=int,default=42828)
    p.add_argument("--seconds",type=int,default=240)
    p.add_argument("--max-per-family",type=int,default=2)
    a=p.parse_args()
    if not (a.ipv4 or a.ipv6) or not (1024<=a.port<=65535 and
         10<=a.seconds<=600 and 1<=a.max_per_family<=2):
        p.error("Specify your host's Wi-Fi address(es), port 1024+, 10–600 sec; at most 2 verified replies per family")
    active={}
    try:
        for label,family,address in (("IPv4",socket.AF_INET,a.ipv4),("IPv6",socket.AF_INET6,a.ipv6)):
            if address:
                try: active[label]=(listener(family,address,a.port),address)
                except (OSError,ValueError) as e:
                    print(f"{label}_BIND_FAILED: {type(e).__name__}, errno={getattr(e,'errno',None)}",file=sys.stderr)
                    return 2
        code=f"{secrets.randbelow(100_000_000):08d}"
        print("Temporary test code (do not share):", code, flush=True)
        for label,(_,address) in active.items():
            print(f"{label} peer to type on phone: {address.split('%')[0]} port {a.port}",flush=True)
        with concurrent.futures.ThreadPoolExecutor(max_workers=len(active)) as executor:
            jobs={label:executor.submit(serve,s,code.encode(),a.seconds,a.max_per_family)
                  for label,(s,_) in active.items()}
            for label,future in jobs.items(): print(f"{label}_VERIFIED_REPLIES={future.result()}")
        return 0
    finally:
        for sock,_ in active.values(): sock.close()

if __name__=="__main__": raise SystemExit(main())
