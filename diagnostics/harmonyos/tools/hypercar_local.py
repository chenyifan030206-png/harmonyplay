"""Read one plain-text HyperCar log locally. Emit only ordered, allowlisted labels."""
import json
import os
import re
import sys

FAILURES = {'association','authentication','ip_provisioning','ap_not_found','ap_no_response','user_reject','unknown'}
BIND = {'ok','already_bound','android_exception','android_refused','not_wifi','capabilities_unavailable',
        'unverified_network','no_usable_address','no_invitation_route','access_point_mismatch',
        'credentials_superseded','receiver_proof_missing'}
CALLBACK = {'available','unavailable','link_properties','capabilities','lost','lost_ignored'}


def field(line, name):
    token = re.search(r'(?:^|\s)' + name + r'=([a-z_]+)(?=\s|$)', line)
    return token.group(1) if token else ''


def event(line):
    stage = field(line, 'framework_failure')
    if stage in FAILURES:
        return 'FRAMEWORK_' + stage.upper()
    callback = field(line, 'callback')
    if callback in CALLBACK and ('request_id=' in line or 'WIFI' in line):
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
    if 'WIFI: 本轮局域网请求已丢失' in line:
        return 'REQUEST_LOST'
    return ''


def compact(lines):
    events = []
    truncated = False
    for raw in lines:
        if len(raw) > 8192:
            truncated = True
            continue
        key = event(raw)
        if key:
            if len(events) == 120:
                events.pop(0)
                truncated = True
            events.append(key)
    return dict(schema='linkprobe.hypercar.local.1', source='USER_SELECTED_TEXT',
                events=events, truncated=truncated, cause='UNDETERMINED', carPlaySession='UNTESTED')


def main():
    if len(sys.argv) != 2:
        print('Usage: python hypercar_local.py <one extracted UTF-8 log>')
        return 2
    try:
        if not os.path.isfile(sys.argv[1]) or os.path.getsize(sys.argv[1]) > 16 * 1024 * 1024:
            raise ValueError
        with open(sys.argv[1], encoding='utf-8-sig', errors='strict') as contents:
            print(json.dumps(compact(contents), indent=2))
        return 0
    except (ValueError, OSError):
        print('Read failed. Select a single UTF-8 text log up to 16 MiB.')
        return 1


if __name__ == '__main__':
    sys.exit(main())
