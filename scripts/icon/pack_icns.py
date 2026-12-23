# iconset 폴더의 PNG를 .icns로 묶음 (iconutil 대체)
import struct, sys, os
d, out = sys.argv[1], sys.argv[2]
m = [("icp4","16x16"),("ic11","16x16@2x"),("icp5","32x32"),("ic12","32x32@2x"),("ic07","128x128"),
     ("ic13","128x128@2x"),("ic08","256x256"),("ic14","256x256@2x"),("ic09","512x512"),("ic10","512x512@2x")]
body = b""
for t, n in m:
    data = open(os.path.join(d, f"icon_{n}.png"), "rb").read()
    body += t.encode() + struct.pack(">I", len(data) + 8) + data
open(out, "wb").write(b"icns" + struct.pack(">I", len(body) + 8) + body)
