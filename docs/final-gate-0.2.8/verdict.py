#!/usr/bin/env python3
"""Offline decision tool for bounded redacted HarmonyPlay schema-3 exports."""
import argparse
from collections import defaultdict
import json
from pathlib import Path
import re
import sys

CAP=512*1024
MAX_EVENTS=1000
MAX_COMBINED=4096
PLATFORMS={"NATIVE","ANDROID"}
SOURCES={"HOST","BENCH_PHONE","CAR_PHONE","RECEIVER_USER"}
RESULTS={"PASS","FAIL","WAIT","UNKNOWN","UNSUPPORTED","NOT_RUN"}
KEY=("platform","build","commit","runId","leaseAlias","generation")
FORMATS={
    "build":r"[0-9]{1,8}(?:\.[0-9]{1,8}){0,4}","commit":r"(?:[a-f0-9]{7,40}|UNKNOWN)",
    "runId":r"[A-Za-z0-9_-]{1,80}","leaseAlias":r"[A-Za-z0-9_-]{1,80}",
    **{k:r"[A-Z0-9_]{1,64}" for k in ("stage","code","detailCategory","evidenceKind")}}
ENUMS={"platform":PLATFORMS,"source":SOURCES,"result":RESULTS}
INTS={"generation","elapsedMs"}
FIELDS=set(FORMATS)|set(ENUMS)|INTS|{"schema"}
STAGES={"IPv4":"BENCH_ACK_V4","IPv6":"BENCH_ACK_V6"}
RECEIVER={"display":"RECEIVER_DISPLAY_CONFIRMED","audio":"RECEIVER_AUDIO_CONFIRMED",
          "navigation":"NAV_CUE_CONFIRMED","disconnect":"DISCONNECT_CONFIRMED"}
CAR_ERRORS={"WIFI_NOT_VISIBLE","MULTIPLE_WIFI","SOURCE_MISSING","ROUTE_MISSING","ROUTE_UNKNOWN",
            "SCOPE_MISMATCH","NETWORK_CHANGED","TCP_ENETUNREACH","TCP_TIMEOUT","TCP_REFUSED",
            "NO_PEER_DISCOVERY","NO_INVITE_OBSERVED"}

def verify(e):
    if not isinstance(e,dict) or e.keys()!=FIELDS or e["schema"]!=3:
        raise ValueError("expected event schema 3")
    for k,values in ENUMS.items():
        if not isinstance(e[k],str) or e[k] not in values: raise ValueError("invalid enum")
    for k,p in FORMATS.items():
        if not isinstance(e[k],str) or not re.fullmatch(p,e[k]): raise ValueError("invalid field format")
    for k in INTS:
        if type(e[k]) is not int or not 0<=e[k]<2**53: raise ValueError("invalid time or generation")
    return e

def load(path):
    p=Path(path)
    with p.open("rb") as f: raw=f.read(CAP+1)
    if len(raw)>CAP: raise ValueError("export too large")
    contents=raw.decode("utf-8-sig")
    if p.suffix==".jsonl":
        events=[json.loads(s) for s in contents.splitlines() if s.strip()]
    else:
        wrapper=json.loads(contents)
        if not isinstance(wrapper,dict) or set(wrapper)!={"schema","events"} or wrapper["schema"]!=3:
            raise ValueError("expected schema-3 summary")
        events=wrapper["events"]
    if not isinstance(events,list) or len(events)>MAX_EVENTS: raise ValueError("invalid event count")
    return [verify(e) for e in events]

def auth(e):
    return (e["platform"],e["source"],e["stage"],e["result"],e["evidenceKind"])==(
        "ANDROID","CAR_PHONE","AUTHORIZED_SESSION","PASS","AUTHORIZED_SESSION")

def key(e): return tuple(e[k] for k in KEY)

def add_receiver(events, answers, selected=None):
    authorized={key(e) for e in events if auth(e) and (selected is None or e["runId"]==selected)}
    if len(authorized)!=1: raise ValueError("need one identifiable authorized session")
    chosen=next(iter(authorized))
    record=[e for e in events if key(e)==chosen]
    stamp=max(e["elapsedMs"] for e in record)
    out=list(events)
    for field,value in answers.items():
        if value is None: continue
        present={e["result"] for e in record if e["source"]=="RECEIVER_USER" and e["stage"]==RECEIVER[field]}
        if present and present!={value}: raise ValueError("conflicting receiver reports")
        if not present:
            out.append(dict(zip(KEY,chosen),schema=3,elapsedMs=stamp,source="RECEIVER_USER",
                 stage=RECEIVER[field],result=value,evidenceKind="USER_CONFIRMED",code="USER_REPORTED",
                 detailCategory="RECEIVER"))
    return out

def decide(events, comparable=False):
    if len(events)>MAX_COMBINED: raise ValueError("too many events")
    runs=defaultdict(list)
    for e in events: runs[key(verify(e))].append(e)
    bench={}
    for platform in sorted(PLATFORMS):
        bench[platform]={}
        for family,stage in STAGES.items():
            tail=stage[-2:]
            def classify(run):
                ack=[e for e in run if e["stage"]==stage]
                if any(e["result"]=="PASS" and e["evidenceKind"]=="REMOTE_ACK" for e in ack):
                    return "PASS"
                terminal=[e for e in run if e["stage"] in {stage,*(f"BENCH_{s}_{tail}" for s in ("SOURCE","ROUTE","BIND","TCP"))}]
                if any(e["result"]=="FAIL" and e["code"] in
                       CAR_ERRORS-{"NETWORK_CHANGED","WIFI_NOT_VISIBLE","MULTIPLE_WIFI","ROUTE_UNKNOWN","NO_PEER_DISCOVERY","NO_INVITE_OBSERVED"}
                       | {"BENCH_ACK_MISMATCH"} for e in terminal):
                    return "FAIL"
                if any(e["result"]=="UNSUPPORTED" for e in terminal): return "UNSUPPORTED"
                return "UNKNOWN"
            values={classify([e for e in r if e["platform"]==platform and e["source"]=="BENCH_PHONE"])
                    for r in runs.values()}-{"UNKNOWN"}
            bench[platform][family]=next(iter(values)) if len(values)==1 else "UNKNOWN"
    sessions=[]
    for run in runs.values():
        starts=[e["elapsedMs"] for e in run if auth(e)]
        if not starts: continue
        values={}
        for label,stage in RECEIVER.items():
            found={e["result"] for e in run if e["elapsedMs"]>=min(starts)
                   and e["source"]=="RECEIVER_USER" and e["stage"]==stage and e["evidenceKind"]=="USER_CONFIRMED"}
            values[label]=next(iter(found)) if len(found)==1 else "UNKNOWN"
        sessions.append(values)
    displays=[v for v in sessions if v["display"]=="PASS"]
    actual=(max(displays,key=lambda v:sum(x=="PASS" for x in v.values())) if displays
            else sessions[0] if len(sessions)==1 else {k:"UNKNOWN" for k in RECEIVER})
    early=not sessions and any(e["platform"]=="ANDROID" and e["source"]=="CAR_PHONE"
             and e["result"] in {"FAIL","UNSUPPORTED"} and e["code"] in CAR_ERRORS for e in events)
    diff=comparable and bench["NATIVE"]=={"IPv4":"PASS","IPv6":"PASS"} and bench["ANDROID"]=={"IPv4":"PASS","IPv6":"FAIL"}
    provider=any(e["platform"]=="NATIVE" and e["stage"]=="NATIVE_CARPLAY_PROVIDER"
                 and e["result"]=="UNSUPPORTED" and e["code"]=="NO_AUTHORIZED_PROVIDER" for e in events)
    local=any(e["platform"]=="NATIVE" and e["source"]=="BENCH_PHONE"
              and e["stage"]=="NATIVE_LOCAL_PLAYBACK" and e["result"]=="PASS" for e in events)
    unavailable=provider and local and bench["NATIVE"]["IPv6"]=="PASS"
    all_results=[v for family in bench.values() for v in family.values()]
    verdict=("ANDROID_DISPLAY_VERIFIED" if displays else "COMPAT_NETWORK_DIFFERENCE_SUPPORTED" if diff else
      "CAR_NETWORK_OR_SESSION_UNRESOLVED" if early and all(v=="PASS" for v in all_results) else
      "ANDROID_TRANSPORT_BLOCKED" if early else
      "NATIVE_LOCAL_CAPABLE_CARPLAY_PROVIDER_UNAVAILABLE" if unavailable else
      "FINAL_BLOCKED" if all(v in {"FAIL","UNSUPPORTED"} for v in all_results) else "INCONCLUSIVE")
    return dict(verdict=verdict,bench=bench,receiver=actual,comparable_bench_asserted=comparable,
               compat_network_difference_supported=bool(diff),native_local_provider_unavailable=bool(unavailable),
               android_basic_verified=all(actual[k]=="PASS" for k in ("display","audio","navigation")))

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("export",nargs="+")
    p.add_argument("--comparable-bench",action="store_true",help="assert both phone environments used the same Wi-Fi and owned peer")
    p.add_argument("--receiver-run",help="only if selecting one of multiple authorized run IDs")
    for name in RECEIVER: p.add_argument("--"+name,choices=("PASS","FAIL","NOT_RUN"))
    a=p.parse_args()
    try:
        events=[e for file in a.export for e in load(file)]
        responses={n:getattr(a,n) for n in RECEIVER}
        if any(x is not None for x in responses.values()): events=add_receiver(events,responses,a.receiver_run)
        print(json.dumps(decide(events,a.comparable_bench),indent=2))
        return 0
    except (ValueError,TypeError,OSError):
        print("INVALID_EXPORT_OR_CONFIRMATION: use a bounded schema-3 export and select one authorized run for manual receiver results.",file=sys.stderr)
        return 2

if __name__=="__main__": raise SystemExit(main())
