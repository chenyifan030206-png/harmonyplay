"""Standalone host bench. No remote addresses, no car protocols, no upload."""
from hashlib import sha256
import json
import socket
import subprocess
from concurrent.futures import ThreadPoolExecutor

W, H, FRAMES = 320, 120, 12
SIZE = W * H * 3
COLORS = ((235, 235, 235), (245, 222, 45), (42, 226, 234), (58, 200, 78),
          (201, 65, 185), (222, 58, 55), (45, 80, 214))

def raw_frame(index):
    line = b''.join(bytes(COLORS[(x * 7) // W]) for x in range(W))
    # Pixel blocks represent low and high bits of the synthetic frame number.
    footer = b''.join((b'\xff\xff\xff' if (index >> (x // 40)) & 1 else b'\x00\x00\x00') for x in range(W))
    return line * (H - 12) + footer * 12

def collect_bytes(listener):
    with listener.accept()[0] as peer:
        peer.settimeout(5)
        chunks = []
        size = 0
        while True:
            chunk = peer.recv(8192)
            if not chunk:
                break
            size += len(chunk)
            if size > 524288:
                raise ValueError('bench bound exceeded')
            chunks.append(chunk)
        return b''.join(chunks)

def run():
    source = b''.join(raw_frame(i) for i in range(FRAMES))
    encoded = subprocess.run(['ffmpeg', '-v', 'error', '-f', 'rawvideo', '-pix_fmt', 'rgb24',
                              '-video_size', f'{W}x{H}', '-framerate', '30', '-i', 'pipe:0',
                              '-an', '-c:v', 'libx264rgb', '-preset', 'ultrafast', '-crf', '0',
                              '-f', 'h264', 'pipe:1'], check=True, input=source, capture_output=True,
                             timeout=15).stdout
    if not encoded:
        raise RuntimeError('no encoded bytes')
    with socket.socket() as listener, ThreadPoolExecutor(max_workers=1) as pool:
        listener.settimeout(5)
        listener.bind(('127.0.0.1', 0))
        listener.listen(1)
        received = pool.submit(collect_bytes, listener)
        with socket.create_connection(listener.getsockname(), timeout=5) as sender:
            sender.sendall(encoded)
        actual = received.result(timeout=6)
    if actual != encoded:
        raise ValueError('received payload differs')
    decoded = subprocess.run(['ffmpeg', '-v', 'error', '-f', 'h264', '-i', 'pipe:0', '-f',
                              'rawvideo', '-pix_fmt', 'rgb24', 'pipe:1'],
                             check=True, input=actual, capture_output=True, timeout=15).stdout
    if decoded != source or len(decoded) // SIZE != FRAMES:
        raise ValueError('decoded pixels differ')
    return {
        'environment': 'HOST', 'scope': 'LOOPBACK_ONLY', 'video': 'SOFTWARE_ENCODE',
        'events': ['BENCH_SOFTWARE_ENCODED', 'BENCH_TCP_LOOPBACK_CONNECTED', 'BENCH_SOFTWARE_DECODED'],
        'frames_decoded_and_pixel_verified': len(decoded) // SIZE, 'encoded_bytes': len(actual),
        'expected_raw_sha256': sha256(source).hexdigest(), 'observed_raw_sha256': sha256(decoded).hexdigest(),
        'carplay': 'UNTESTED', 'hardware_encoder': 'UNTESTED'
    }

if __name__ == '__main__':
    print(json.dumps(run(), indent=2))
