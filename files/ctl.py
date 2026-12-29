"""ctl.py <name> <seconds> [text]: a controller that reconnects, types text once, and keeps the last picture of every connection."""
import os, struct, subprocess, sys, time
import rd, message_pb2 as pb
name, seconds, text = sys.argv[1], float(sys.argv[2]), (sys.argv[3] if len(sys.argv) > 3 else '')
T0 = time.time(); n = 0; typed = False
log = lambda *a: print('%6.1f' % (time.time() - T0), *a, flush=True)

def key(c, **kw):
    for down in (True, False):
        c.send(pb.Message(key_event=pb.KeyEvent(down=down, mode=pb.Legacy, **kw))); time.sleep(0.03)

def save(data, tag):
    if not data: return
    p = '/tmp/%s.ivf' % tag
    with open(p, 'wb') as o:
        o.write(b'DKIF' + struct.pack('<HH4sHHIIII', 0, 32, b'VP80', 1920, 1080, 30, 1, len(data), 0))
        for i, d in enumerate(data): o.write(struct.pack('<IQ', len(d), i) + d)
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', p, '-update', '1', '-fps_mode', 'passthrough', 'out/%s.png' % tag])
    log('picture', tag, subprocess.run(['identify', '-format', '%wx%h %k colours', 'out/%s.png' % tag], capture_output=True, text=True).stdout)

# MODE=map: X11 key codes, as a Linux controller sends them by default
CODES = {**{str(i): i + 9 for i in range(1, 10)}, '0': 19, 'a': 38, 'b': 56, 'c': 54, 'd': 40, 'e': 26, 'f': 41}
def press(c, ch):
    if os.environ.get('MODE') != 'map': return key(c, control_key=pb.Return) if ch is None else key(c, chr=ord(ch))
    for down in (True, False): c.send(pb.Message(key_event=pb.KeyEvent(down=down, mode=pb.Map, chr=36 if ch is None else CODES[ch]))); time.sleep(0.03)

last = None
while time.time() - T0 < seconds:
    try:
        c = rd.Conn(); c.log_in(view=bool(os.environ.get('VIEWONLY')) and n > 0)
    except Exception as e:
        s = repr(e)
        if s != last: log('no session:', s); last = s
        time.sleep(2); continue
    n += 1; last = None
    if os.environ.get('DISP'): c.send(pb.Message(misc=pb.Misc(switch_display=pb.SwitchDisplay(display=int(os.environ['DISP'])))))
    t1 = time.time(); data = []; log('session', n)
    try:
        while time.time() - T0 < seconds:
            if text and not typed and time.time() - t1 > 5:
                typed = True; log('typing')
                for part in text.split('|'):
                    for ch in part: press(c, ch)
                    press(c, None); time.sleep(1.5)
            if os.environ.get('MOVE') and n > 1: c.send(pb.Message(mouse_event=pb.MouseEvent(mask=0, x=300 + int(time.time() * 20) % 200, y=300)))
            try: m = c.recv(0.5)
            except TimeoutError: continue
            k = m.WhichOneof('union')
            if k == 'video_frame' and m.video_frame.WhichOneof('union') == 'vp8s' and m.video_frame.display == int(os.environ.get('DISP') or 0): data += [f.data for f in m.video_frame.vp8s.frames]
            elif k == 'message_box': log('message box:', m.message_box.title, '/', m.message_box.text)
            elif k == 'login_response': log('login response', str(m)[:200])
        c.close()
    except Exception as e:
        log('session', n, 'ended after %.1f s:' % (time.time() - t1), c.end or repr(e))
    log('session', n, 'frames', len(data)); save(data, '%s-%d' % (name, n))
