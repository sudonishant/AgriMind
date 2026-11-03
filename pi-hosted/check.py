#!/usr/bin/env python3
"""No secrets printed; no email, provider or actuator commands issued."""
import subprocess
import sys
from pathlib import Path
import requests

def read_env(path):
    values = {}
    for line in Path(path).read_text().splitlines():
        if line.strip() and not line.lstrip().startswith('#'):
            key, value = line.split('=', 1)
            values[key] = value.strip().strip('"')
    return values

def main():
    env = read_env('/etc/agrimind/agrimind.env')
    failures = 0
    for unit in ('agrimind-api', 'agrimind-edge', 'agrimind-monitor'):
        okay = subprocess.run(['systemctl', 'is-active', '--quiet', unit]).returncode == 0
        print(f'{unit}: {"active" if okay else "NOT ACTIVE"}')
        failures += not okay
    checks = [
        ('authenticated API', 'http://127.0.0.1:8000/api/pi/discovery', {'X-API-Key': env['AGRIMIND_API_TOKEN']}, True),
        ('edge scan', 'https://localhost:8443/camera/scan', {'Authorization': 'Bearer ' + env['AGRIMIND_PI_TOKEN']}, env['REQUESTS_CA_BUNDLE']),
        ('real snapshot', 'https://localhost:8443/camera/frame', {'Authorization': 'Bearer ' + env['AGRIMIND_PI_TOKEN']}, env['REQUESTS_CA_BUNDLE']),
    ]
    for name, url, headers, verify in checks:
        try:
            response = requests.get(url, headers=headers, verify=verify, timeout=(3, 12), allow_redirects=False)
            okay = response.status_code == 200
            if name == 'real snapshot':
                okay = okay and response.headers.get('Content-Type', '').startswith('image/jpeg') and response.content.startswith(b'\xff\xd8')
            print(f'{name}: HTTP {response.status_code} {"OK" if okay else "NOT READY"}')
        except requests.RequestException:
            okay = False
            print(f'{name}: CONNECTION FAILED')
        failures += not okay
    response = requests.get('http://127.0.0.1:8000/api/pi/discovery', timeout=5)
    okay = response.status_code in (401, 403)
    print(f'API unauthorized rejection: {"OK" if okay else "FAILED"}')
    failures += not okay
    print('SMTP delivery, app streaming, remote HTTPS and reboot recovery need separate on-Pi checks.')
    return int(failures > 0)

if __name__ == '__main__':
    sys.exit(main())
