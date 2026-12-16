"""Use the host build of the Pico scene as the source of truth for geometry."""
from pathlib import Path
from subprocess import check_output
from struct import pack
from reference import render, image_crc


def scene(mode, frame):
    lines = check_output(["build/firmware/trace",mode,str(frame)],text=True).splitlines()
    tris = []
    for line in lines[1:]:
        v = list(map(int,line.split()))
        tris.append((v[:3],v[3:6],v[6:9],v[9]))
    return tris,int(lines[0])


def packet(op, seq, payload=b""):
    body = bytes((op,len(payload),seq))+payload
    crc = 0
    for value in body:
        crc ^= value
        for _ in range(8):
            crc = ((crc<<1) ^ (7 if crc&128 else 0))&255
    return bytes([0xa5])+body+bytes([crc])


if __name__=="__main__":
    tris,bg = scene("m",3)
    rev,_ = scene("r",3)
    assert tris==rev[::-1]
    pixels = render(tris,bg)
    assert pixels==render(rev,bg)
    assert len(set(pixels))>=5
    print(f"PASS: projected meshes in both orders CRC {image_crc(pixels):08x}")
    out = Path("build/sim")
    stream = [packet(16,1,pack("<HB",bg,0))]
    for i,(a,b,c,col) in enumerate(tris):
        stream.append(packet(17,i+2,pack("<hhHhhHhhHH",*a,*b,*c,col)))
    stream.append(packet(18,10))
    (out/"mesh.hex").write_text("".join(f"{v:02x}\n" for v in b"".join(stream)))
    (out/"mesh_image.hex").write_text("".join(
        f"{hi:04x}{lo:04x}\n" for lo,hi in zip(pixels[::2],pixels[1::2])))
