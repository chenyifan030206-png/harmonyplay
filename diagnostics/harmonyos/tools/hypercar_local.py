"""Read exported HyperCar text locally; return only fixed labels, never source text."""
from ipaddress import IPv6Address
import json
import os
import re
import sys

FAILURES = {'association','authentication','ip_provisioning','ap_not_found','ap_no_response','user_reject','unknown'}
BIND = {'ok','already_bound','android_exception','android_refused','not_wifi','capabilities_unavailable',
        'unverified_network','no_usable_address','no_invitation_route','access_point_mismatch',
        'credentials_superseded','receiver_proof_missing'}
CALLBACK = {'available','unavailable','link_properties','capabilities','lost','lost_ignored'}
# Source exporter uses HH:mm:ss.SSS + two spaces. Split glued known records without
# treating an arbitrary time token inside a device name or error as a new record.
GLUED = re.compile(r'(?=(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]\.[0-9]{3}\s+'
                   r'(?:PREFLIGHT:|CAR-WIFI-RESUME:|BT-ACCEPT:|BT-S:|HS#|WIFI(?:-JOIN|-BIND|[- :+])|'
                   r'NET(?:[- :+])|SCOPED-CONTROL-ROUTE:|ATTEMPT#|CTRL[-:]|mDNS|IAP2:|!!! CRASH|===== 上次运行))')
META = re.compile(r'(?:^|\s)(?:attempt=|ATTEMPT#)(\d{1,12})\b')
HANDSHAKE = re.compile(r'\bHS#\d{1,12}\s+\+\d{1,12}ms\b')
MAX_EVENTS = 120


def field(line, name):
    token = re.search(r'(?:^|\s)' + name + r'=([a-z_0-9]+)(?=\s|$)', line, re.I)
    return token.group(1).lower() if token else ''


def explicit_link_local_failure(line):
    """NET message identifies the target and describes the very same socket network."""
    m = re.search(r'NET: 控制 socket 失败 network=#\S+\s+(\S+)\s', line)
    if not m or not re.search(r'\bENETUNREACH\b', line):
        return ''
    host, sep, port = m.group(1).rpartition(':')
    if not sep or not port.isdecimal() or not (1 <= int(port) <= 65535):
        return ''
    host = host.removeprefix('[').removesuffix(']')
    base, mark, scope = host.partition('%')
    try:
        addr = IPv6Address(base)
    except ValueError:
        return ''
    if not addr.is_link_local:
        return ''
    scope_ok = not mark or re.fullmatch(r'[A-Za-z0-9_.-]{1,32}', scope) is not None
    # Android's summary target may be unscoped; verify the same target and
    # port against the scoped destination in the extended ConnectException.
    attempt = re.search(r'\bfailed to connect to /\[?([0-9A-Fa-f:]+)%([A-Za-z0-9_.-]{1,32})\]?\s+'
                        r'\(port ([0-9]{1,5})\)', line, re.I)
    if attempt:
        try:
            same_target = IPv6Address(attempt.group(1)) == addr and int(attempt.group(3)) == int(port)
        except ValueError:
            same_target = False
        scope_ok = scope_ok and same_target and (not scope or scope == attempt.group(2))
        if scope_ok:
            scope = attempt.group(2)
    iface = re.search(r'(?:^|[\s；;])if=([^\s；;]+)', line)
    if (scope_ok and scope and (not iface or iface.group(1) == scope) and
            re.search(r'\bipv4=\[(?!-\]|\])[^\]\r\n]+\]\s+ipv6=0\b', line)):
        return 'CONTROL_V6_LL_UNREACHABLE_WITH_V4_NO_V6'
    return 'CONTROL_V6_LL_UNREACHABLE'


def event(line):
    # Structural and author-supplied literals only. An identification dump is
    # neither a useful event nor an input for any byte or credential parser.
    if '0x1d01 原始体=' in line or 'CRASH|' in line:
        return ''
    if '===== 上次运行' in line:
        return 'PRIOR_RUN_HEADER'
    if '!!! CRASH（线程' in line or '!!! CRASH (thread' in line:
        return 'EXPLICIT_CRASH_LINE'
    if 'CAR-WIFI-RESUME:' in line and field(line, 'skipped') == 'target_not_selected':
        return 'CACHED_RESUME_SKIPPED_NO_TARGET'
    if 'BT-ACCEPT:' in line:
        return 'BT_SOCKET_ACCEPT_REPORTED'
    if 'iap2 link ready' in line:
        return 'IAP2_LINK_READY'
    if 'iap2 0x1d01' in line:
        if 'CarPlayStartSession(0x4301)=会发' in line:
            return 'DECLARES_START_SESSION'
        if '(0x5702)=不收' in line and '(0x5703)=不发' in line:
            return 'LEGACY_EXCHANGE_NOT_DECLARED'
    if 'iap2 无线 CarPlay 档案=B' in line:
        return 'PROFILE_B_REPORTED'
    if 'iap2 无线 CarPlay 档案=A' in line:
        return 'PROFILE_A_REPORTED'
    if 'certificate-chain=verified' in line and ('MGU-AUTH:' in line or 'iap2 tx=0xaa02' in line):
        return 'LOCAL_CERT_CHAIN_VERIFIED'
    if 'signature=verified' in line and ('MGU-AUTH: AA03' in line or 'iap2 rx=0xaa03' in line):
        return 'LOCAL_CHALLENGE_SIGNATURE_VERIFIED'
    if 'peer_rejected' in line and ('AA04' in line or 'iap2 rx=0xaa04' in line):
        return 'PEER_AUTH_REJECTION_REPORTED'
    if 'MFi RFCOMM written' in line and 'id=0xaa05' in line:
        return 'LOCAL_AUTH_RESULT_WRITTEN'
    if 'PHASE ' in line and ' -> EA_AND_HID ' in line:
        return 'EA_HID_PHASE_ENTERED'
    if 'iap2 tx=0x4300' in line:
        return 'AVAILABILITY_TX_REPORTED'
    if re.search(r'iap2 rx=0x4301(?:（晚到）)? airPlayPort=', line):
        return 'ENDPOINT_REPORTED'
    if 'iap2 0x4301 自带 AP 已更新' in line:
        return 'NETWORK_PARAMETERS_REPORTED'
    if 'iap2 rx=0x5703 ssid=' in line:
        return 'NETWORK_PARAMETERS_REPORTED'
    if re.search(r'\biap2 0x4301 在 (?:\d+s 窗口内|本轮等待窗口内)未到', line):
        return 'ENDPOINT_WAIT_WINDOW_EXPIRED'
    if HANDSHAKE.search(line) and re.search(r'\bEOF\b', line, re.I) and field(line, 'local_cancel') == 'false':
        return 'HANDSHAKE_EOF_NO_LOCAL_CANCEL_REPORTED'
    if 'ATTEMPT#' in line and field(line, 'outcome') in {'finished','failed','stopped'}:
        if (field(line, 'last') == 'ctrl_registered' and field(line, 'record') == 'false' and
                field(line, 'invite') == 'false'):
            return 'ENDED_AT_LOCAL_CTRL_REGISTRATION'
        return 'ATTEMPT_END_REPORTED'
    if 'SCOPED-CONTROL-ROUTE:' in line and field(line, 'state') in {
            'ready','missing_link','scope_mismatch','missing_source','no_on_link_route','not_unicast'}:
        marker = field(line, 'family')
        if marker in {'v4','v6_ll'}:
            return 'ROUTE_' + marker.upper() + '_' + field(line, 'state').upper()
    if 'WIFI ' in line and '已绑定车机网络' in line:
        return 'WIFI_NETWORK_BOUND'
    if 'mDNS 注册成功' in line:
        return 'LOCAL_MDNS_REGISTERED'
    if '✓ 车机 ctrl 邀请' in line:
        return 'PEER_CTRL_INVITE_REPORTED'
    route_error = explicit_link_local_failure(line)
    if route_error:
        return route_error
    if re.search(r'\bmDNS\b', line, re.I) and 'EADDRNOTAVAIL' in line:
        return 'MDNS_ADDR_UNAVAILABLE_REPORTED'
    stage = field(line, 'framework_failure')
    if stage in FAILURES:
        return 'FRAMEWORK_' + stage.upper()
    callback = field(line, 'callback')
    if callback in CALLBACK and ('request_id=' in line or 'WIFI' in line):
        if callback == 'link_properties' and field(line, 'v6_count') == '0':
            n = field(line, 'v4_count')
            if n.isdecimal() and 0 < int(n) < 100:
                return 'CALLBACK_LINK_PROPERTIES_V4_NO_V6'
        return 'CALLBACK_' + callback.upper()
    phase = field(line, 'phase')
    result = field(line, 'result')
    if phase in ('verify', 'bind_precheck', 'bind') and result in BIND:
        return phase.upper() + '_' + result.upper()
    if 'request_id=' in line and 'request_submitted' in line:
        return 'REQUEST_SUBMITTED'
    if 'WIFI: 加入热点' in line:
        return 'JOIN_INTENT'
    if 'WIFI: 入网未完成' in line:
        return 'JOIN_INCOMPLETE'
    if 'WIFI: 本轮局域网请求已丢失' in line or 'WIFI-LOST:' in line:
        return 'REQUEST_LOST'
    return ''


def compact(lines):
    events = []
    attempts = set()
    identifiers = set()
    history = False
    truncated = False
    for raw in lines:
        if '\ufffd' in raw or re.search(r'[\x00-\x08\x0b\x0c\x0e-\x1f]', raw):
            truncated = True
            raw = raw.split('\ufffd', 1)[0]
            raw = raw.split('\x00', 1)[0]
        for line in GLUED.split(raw):
            if line.lstrip().startswith('#'):
                continue  # Export summary header has no chronological position.
            if len(line) > 8192:
                truncated = True
                continue
            key = event(line)
            if not key:
                continue
            if key == 'PRIOR_RUN_HEADER':
                history = True  # history is not an observed crash
            if key in {'PRIOR_RUN_HEADER','EXPLICIT_CRASH_LINE'}:
                continue  # do not attribute to the selected attempt
            attempts.update(META.findall(line))
            m = HANDSHAKE.search(line)
            if m:
                identifiers.add(m.group(0).split()[0])
            if len(events) == MAX_EVENTS:
                events.pop(0)
                truncated = True
            events.append(key)
    present = set(events)
    mixed = len(attempts) > 1 or history
    endpoint = 'ENDPOINT_REPORTED' in present
    bindings = {'WIFI_NETWORK_BOUND','BIND_OK','BIND_ALREADY_BOUND'}
    bound = bool(bindings & present)
    errors = {'CONTROL_V6_LL_UNREACHABLE_WITH_V4_NO_V6','CONTROL_V6_LL_UNREACHABLE'}
    control_error = next((x for x in reversed(events) if x in errors), '')
    control_after_bind = bool(control_error and bound and any(
        e in bindings for e in events[:len(events) - 1 - events[::-1].index(control_error)]))
    ended = bool({'ENDED_AT_LOCAL_CTRL_REGISTRATION','ATTEMPT_END_REPORTED'} & present)
    last = ('PEER_CTRL_INVITE_REPORTED' if 'PEER_CTRL_INVITE_REPORTED' in present else
            'LOCAL_CTRL_REGISTERED_NOT_PEER_INVITE' if
            {'LOCAL_MDNS_REGISTERED','ENDED_AT_LOCAL_CTRL_REGISTRATION'} & present else
            'WIFI_BOUND_REPORTED' if bound else 'WIFI_AVAILABLE_REPORTED' if 'CALLBACK_AVAILABLE' in present else
            'WIFI_REQUEST_SUBMITTED' if 'REQUEST_SUBMITTED' in present else
            'ENDPOINT_REPORTED' if endpoint else
            'EA_HID_PHASE_ENTERED' if 'EA_HID_PHASE_ENTERED' in present else
            'LOCAL_AUTH_RESULT_WRITTEN' if 'LOCAL_AUTH_RESULT_WRITTEN' in present else
            'IAP2_LINK_READY' if 'IAP2_LINK_READY' in present else 'NOT_ESTABLISHED')
    next_evidence = ('CONTROL_SESSION_OBSERVATION' if last == 'PEER_CTRL_INVITE_REPORTED' else
                     'SAME_NETWORK_REACHABLE_ENDPOINT_OR_VALIDATED_PEER_INVITATION' if bound else
                     'WIFI_ADDRESS_AND_BOUND_ROUTE' if
                     (endpoint or 'REQUEST_SUBMITTED' in present or 'CALLBACK_AVAILABLE' in present) else
                     'VALID_ENDPOINT_OR_ADMITTED_PEER_INVITATION' if last != 'NOT_ESTABLISHED' else
                     'ATTEMPT_WITH_SESSION_EVIDENCE')
    if mixed:
        last = next_evidence = 'SELECT_ONE_ATTEMPT_WITHOUT_HISTORY'
    if mixed:
        evidence = 'MULTIPLE_ATTEMPTS_OR_HISTORY'
    elif control_after_bind and control_error == 'CONTROL_V6_LL_UNREACHABLE_WITH_V4_NO_V6' and 'PEER_CTRL_INVITE_REPORTED' not in present:
        evidence = 'BOUND_WIFI_V4_WITHOUT_V6_SOURCE_AT_SCOPED_CONTROL_FAILURE'
    elif 'PEER_AUTH_REJECTION_REPORTED' in present and not endpoint and not bound and len(identifiers) <= 1:
        evidence = 'EXPLICIT_PEER_AUTH_REJECTION_REPORTED'
    elif 'FRAMEWORK_USER_REJECT' in present and not bound:
        evidence = 'EXPLICIT_SYSTEM_WIFI_REJECTION_REPORTED'
    elif ended:
        evidence = 'ATTEMPT_END_REPORTED'
    elif truncated:
        evidence = 'INPUT_TRUNCATED_OR_DAMAGED'
    else:
        evidence = 'FINAL_OUTCOME_NOT_SHOWN'
    return dict(schema='linkprobe.hypercar.local.2', source='USER_SELECTED_TEXT', events=events, truncated=truncated,
                multipleAttemptsOrHistory=mixed, handshakeCount=len(identifiers), lastEvidence=last,
                nextEvidence=next_evidence, evidence=evidence, cause='UNDETERMINED', carPlaySession='UNTESTED')


def main():
    if len(sys.argv) != 2:
        print('Usage: python hypercar_local.py <one extracted UTF-8 log>')
        return 2
    try:
        if not os.path.isfile(sys.argv[1]) or os.path.getsize(sys.argv[1]) > 16 * 1024 * 1024:
            raise ValueError
        with open(sys.argv[1], encoding='utf-8-sig', errors='replace') as contents:
            print(json.dumps(compact(contents), indent=2))
        return 0
    except (ValueError, OSError):
        print('Read failed. Select a single UTF-8 text log up to 16 MiB.')
        return 1


if __name__ == '__main__':
    sys.exit(main())
