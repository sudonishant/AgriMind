#!/usr/bin/env python3
"""Sandbox integration: synthetic frames, real local TLS/HTTP; no Pi or SMTP used."""
import os
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

import cv2
import numpy as np
import requests

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'backend'))
from scan_preview import annotate_and_store
from datetime import datetime, timezone


def port():
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        return sock.getsockname()[1]


def main():
    processes = []
    with tempfile.TemporaryDirectory(prefix='agrimind-pi-test-') as directory:
        temp = Path(directory)
        cert, key = temp / 'localhost.crt', temp / 'localhost.key'
        subprocess.run(['openssl', 'req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '1', '-subj', '/CN=localhost', '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1', '-addext', 'basicConstraints=critical,CA:TRUE', '-keyout', str(key), '-out', str(cert)], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        scan = temp / 'scan.json'
        annotate_and_store(np.zeros((120, 160, 3), dtype=np.uint8), [], scan, datetime.now(timezone.utc).isoformat())
        edge_port, api_port = port(), port()
        env = {**os.environ, 'AGRIMIND_MODE': 'hardware', 'AGRIMIND_API_TOKEN': 'smoke-owner-token', 'AGRIMIND_PI_TOKEN': 'smoke-distinct-edge-token', 'AGRIMIND_PI_SIMULATION': 'false', 'AGRIMIND_PI_OUTPUTS_ENABLED': 'false', 'AGRIMIND_GPIO_ENABLED': 'false', 'AGRIMIND_CAMERA_FROM_SCAN': 'true', 'AGRIMIND_ALERT_CLASSIFIER': 'local_scan', 'AGRIMIND_PI_EDGE_URL': f'https://localhost:{edge_port}', 'AGRIMIND_DB_PATH': str(temp / 'test.sqlite3'), 'EDGE_SCAN_PATH': str(scan), 'REQUESTS_CA_BUNDLE': str(cert), 'GEMINI_API_KEY': '', 'OPENROUTER_API_KEY': '', 'GEMINI_LIVE_ENABLED': 'false', 'SMTP_USERNAME': '', 'SMTP_PASSWORD': '', 'SMTP_FROM': ''}
        commands = [
            [sys.executable, '-m', 'gunicorn', '--bind', f'127.0.0.1:{edge_port}', '--workers', '1', '--threads', '8', '--certfile', str(cert), '--keyfile', str(key), 'pi_edge_script:app'],
            [sys.executable, '-m', 'uvicorn', 'main:app', '--host', '127.0.0.1', '--port', str(api_port), '--workers', '1', '--no-access-log'],
        ]
        log = (temp / 'server.log').open('w+')
        try:
            for command in commands:
                processes.append(subprocess.Popen(command, cwd=ROOT / 'backend', env=env, stdout=log, stderr=log))
            api = f'http://127.0.0.1:{api_port}'
            edge = f'https://localhost:{edge_port}'
            for attempt in range(100):
                try:
                    if requests.get(api + '/api/pi/discovery', timeout=0.5).status_code == 401 and requests.get(edge + '/camera/frame', verify=str(cert), timeout=0.5).status_code == 401:
                        break
                except requests.RequestException:
                    pass
                time.sleep(0.1)
            else:
                raise RuntimeError('servers did not become ready')
            headers = {'X-API-Key': env['AGRIMIND_API_TOKEN']}
            for endpoint in ['/api/pi/discovery', '/api/pi/camera/scan', '/api/pi/camera/frame']:
                response = requests.get(api + endpoint, headers=headers, timeout=10)
                assert response.status_code == 200, (endpoint, response.status_code, response.text[:250])
            response = requests.get(api + '/api/pi/camera/frame', headers=headers, timeout=10)
            assert response.headers['Content-Type'].startswith('image/jpeg') and response.content.startswith(b'\xff\xd8')
            assert requests.get(api + '/api/pi/discovery', timeout=3).status_code == 401
            assert requests.get(edge + '/camera/frame', verify=str(cert), timeout=3).status_code == 401
            print('PASS: real loopback TLS, authenticated camera scan/JPEG relay, API/edge unauthorized rejection. Frames were SYNTHETIC TEST FIXTURES, not Pi captures.')
        except Exception:
            log.flush()
            print((temp / 'server.log').read_text(), file=sys.stderr)
            raise
        finally:
            for process in processes:
                process.terminate()
            for process in processes:
                try:
                    process.wait(timeout=8)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()
            log.close()


if __name__ == '__main__':
    main()
