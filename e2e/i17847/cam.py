"""Direct-IP controller: one View Camera (or remote desktop) session to 127.0.0.1:21118. The password comes from RD_PW.
usage: cam.py <label> <seconds> <out dir> [desktop] -> one JSON line"""
import hashlib, json, os, secrets, socket, sys, time
import av
import message_pb2 as pb

LOGIN = int(os.environ.get('LOGIN_TIMEOUT', '40'))


def frame(data):
    n = len(data)
    for size, tag in ((0x3F, 0), (0x3FFF, 1), (0x3FFFFF, 2)):
        if n <= size:
            return ((n << 2) | tag).to_bytes(tag + 1, 'little') + data
    return ((n << 2) | 3).to_bytes(4, 'little') + data


class Conn:
    def __init__(self):
        self.sock = socket.create_connection(('127.0.0.1', 21118), timeout=10)
        self.buf, self.dec = b'', av.CodecContext.create('vp8', 'r')
        self.frames, self.pics, self.last, self.kinds = 0, 0, None, set()

    def need(self, n, deadline):
        while len(self.buf) < n:
            left = deadline - time.time()
            if left <= 0:
                raise TimeoutError
            self.sock.settimeout(left)
            chunk = self.sock.recv(1 << 20)
            if not chunk:
                raise EOFError('the peer closed the connection')
            self.buf += chunk

    def recv(self, timeout):
        deadline = time.time() + timeout
        self.need(1, deadline)
        head = (self.buf[0] & 3) + 1
        self.need(head, deadline)
        n = int.from_bytes(self.buf[:head], 'little') >> 2
        self.need(head + n, deadline)
        msg = pb.Message()
        msg.ParseFromString(self.buf[head:head + n])
        self.buf = self.buf[head + n:]
        kind = msg.WhichOneof('union')
        if kind == 'video_frame':
            vk = msg.video_frame.WhichOneof('union')
            self.kinds.add(vk)
            if vk == 'vp8s':
                for f in msg.video_frame.vp8s.frames:
                    self.frames += 1
                    try:
                        for pic in self.dec.decode(av.Packet(f.data)):
                            self.pics += 1
                            self.last = pic
                    except av.error.FFmpegError:
                        pass
        elif kind == 'test_delay' and not msg.test_delay.from_client:
            self.send(msg)
        return msg

    def send(self, msg):
        self.sock.sendall(frame(msg.SerializeToString()))


label, seconds, out_dir = sys.argv[1], float(sys.argv[2]), sys.argv[3]
desktop = 'desktop' in sys.argv[4:]
out = {'case': label}
t0 = time.time()
try:
    c = Conn()
    while True:
        msg = c.recv(20)
        if msg.WhichOneof('union') == 'hash':
            break
    first = hashlib.sha256(os.environ['RD_PW'].encode() + msg.hash.salt.encode()).digest()
    lr = pb.LoginRequest(
        username='127.0.0.1', password=hashlib.sha256(first + msg.hash.challenge.encode()).digest(),
        my_id='e2eprobe', my_name='e2eprobe', session_id=secrets.randbits(63) + 1, version='1.5.5', my_platform='Linux',
        option=pb.OptionMessage(supported_decoding=pb.SupportedDecoding(ability_vp8=1, prefer=pb.SupportedDecoding.VP8),
                                disable_audio=pb.OptionMessage.Yes))
    if not desktop:
        lr.view_camera.SetInParent()
    c.send(pb.Message(login_request=lr))
    deadline = time.time() + LOGIN
    while True:
        msg = c.recv(max(1, deadline - time.time()))
        if msg.WhichOneof('union') == 'login_response':
            r = msg.login_response
            if r.WhichOneof('union') == 'error':
                raise RuntimeError('login: ' + r.error)
            out['login_s'] = round(time.time() - t0, 1)
            out['displays'] = [f'{d.name if not desktop else "display"} {d.width}x{d.height}' for d in r.peer_info.displays]
            break
    end = time.time() + seconds
    while time.time() < end:
        try:
            c.recv(min(0.5, max(0.05, end - time.time())))
        except TimeoutError:
            pass
    c.send(pb.Message(misc=pb.Misc(close_reason='e2e case done')))
    time.sleep(0.5)
    c.sock.close()
except Exception as e:  # report, do not hide
    out['error'] = f'{type(e).__name__}: {e}'
if 'c' in globals():
    out.update(frames=c.frames, decoded=c.pics, codecs=sorted(k for k in c.kinds if k))
    if c.last is not None:
        out['size'] = f'{c.last.width}x{c.last.height}'
        c.last.to_image().save(os.path.join(out_dir, label + '.png'))
print(json.dumps(out), flush=True)
