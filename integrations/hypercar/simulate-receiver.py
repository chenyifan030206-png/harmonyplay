#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Generic software receiver fixture; no transport, pairing, packet capture or vehicle I/O."""
import csv
import hashlib
import json
import subprocess as p
import sys
from pathlib import Path

from PIL import Image, ImageDraw

csv_path, out_dir = Path(sys.argv[1]), Path(sys.argv[2])
out_dir.mkdir(parents=True, exist_ok=True)
with csv_path.open(newline="") as fixture:
    modes = list(csv.DictReader(fixture))
if not modes:
    raise ValueError("Empty receiver fixture")
panels, results = [], []
for m in modes:
    ints = {k: int(v) for k, v in m.items() if k != "name"}
    sw, sh = ints["screen_w"], ints["screen_h"]
    x, y, w, h = (ints["content_" + k] for k in ("x", "y", "w", "h"))
    fmt = (sw, sh)
    img = Image.new("RGB", fmt, "#0b1016")
    draw = ImageDraw.Draw(img)
    sx, sy, ws, hs = (ints["safe_" + k] for k in ("x", "y", "w", "h"))
    draw.rectangle((sx, sy, sx+ws-1, sy+hs-1), fill="#273040")
    draw.rectangle((x, y, x+w-1, y+h-1), fill="#146047", outline="#52dbac", width=3)
    # Receiver reference UI, not a claim about proprietary touch transport.
    srcw, srch = ints["source_w"], ints["source_h"]
    def local(px, py):
        if x <= px < x+w and y <= py < y+h:
            return ((px-x)/w, (py-y)/h)
    targets = [(0.1,0.1),(0.9,0.1),(0.50,0.50),(0.1,0.9),(0.9,0.9)]
    for u, v in targets:
        px, py = x+round(u*w), y+round(v*h)
        uu,vv = local(px,py)
        assert abs(uu-u) <= 1/w and abs(vv-v) <= 1/h
        # Bound and round-trip the reference source coordinates at displayed scale.
        source_x, source_y = min(srcw-1, int(uu*srcw)), min(srch-1, int(vv*srch))
        assert 0 <= source_x < srcw and 0 <= source_y < srch
        assert abs(source_x/srcw-uu) <= 1/srcw + 1e-12
        assert abs(source_y/srch-vv) <= 1/srch + 1e-12
        draw.line((px-12,py,px+12,py), fill="#ffd479", width=3)
        draw.line((px,py-12,px,py+12), fill="#ffd479", width=3)
    for px,py in ((x-1,y),(x+w,y),(x,y-1),(x,y+h)):
        assert local(px,py) is None
    enc=p.run(["ffmpeg","-v","error","-f","rawvideo","-pixel_format","rgb24",
               "-video_size",f"{sw}x{sh}","-framerate","30","-i","pipe:0","-frames:v","1","-an",
               "-c:v","libx264rgb","-preset","ultrafast","-crf","0","-f","h264","pipe:1"],
              input=img.tobytes(),capture_output=True,check=True).stdout
    dec=p.run(["ffmpeg","-v","error","-f","h264","-i","pipe:0","-frames:v","1",
              "-f","rawvideo","-pix_fmt","rgb24","pipe:1"],
              input=enc,capture_output=True,check=True).stdout
    assert dec==img.tobytes(), m["name"]
    decoded=Image.frombytes("RGB",fmt,dec)
    decoded.thumbnail((376,204))
    panels.append((m["name"],f"{srcw}x{srch} -> {sw}x{sh} | fit {w}x{h}",decoded))
    results.append({"case":m["name"],"screen":fmt,"source":[srcw,srch],"content":[x,y,w,h],"decoded_sha256":hashlib.sha256(dec).hexdigest(),
                    "reference_points":len(targets), "outside_probes":4})
sheet=Image.new("RGB",(1200,47+((len(panels)+2)//3)*234),"#18212b")
d=ImageDraw.Draw(sheet)
d.text((16,11),"HyperCar | desktop receiver geometry fixture (not a vehicle capture)",fill="white")
for i,(label, dims, panel) in enumerate(panels):
    xx,yy=16+(i%3)*396,38+(i//3)*234
    d.text((xx,yy),label+" | "+dims,fill="white")
    sheet.paste(panel,(xx,yy+17))
sheet.save(out_dir/"receiver-geometry-preview.png",optimize=True)
(out_dir/"receiver-geometry-report.json").write_text(json.dumps(results,indent=2)+"\n")
print(f"{len(results)} screen layouts; {len(results)*5} reference points; {len(results)*4} out-of-content probes; all lossless software frames verified.")
