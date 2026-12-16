"""Generate a deterministic command trace and full linear framebuffer oracles."""
from pathlib import Path
import random
from reference import render, image_crc


def quad(x,y,w,h,z,color):
    a,b,c,d = [(16*i,16*j,z) for i,j in ((x,y),(x+w,y),(x+w,y+h),(x,y+h))]
    return [(a,b,c,color),(a,d,c,color+1)]


def generate():
    region = quad(0,0,320,240,65535,0xf800)
    moving = quad(483,310,32,32,20,0x7800)
    edges = [((-32768,-32768,1),(32767,-32768,4),(-32768,32767,6),10),
             ((-32768,8,1),(32767,8,65535),(168,880,20000),0x87ab),
             ((8,8,65535),(8,1032,0),(1032,8,10000),0x4321),
             ((8,8,0),(1032,8,50000),(8,1032,65535),0x9876),
             ((-55,-25,0),(-1,-9,2),(-5,-3,3),12),
             ((10216,7656,0),(32767,7679,0),(10216,32767,0),33)]
    rng = random.Random(3758)
    def vertex():
        return (rng.randrange(-400,2200),rng.randrange(-400,2200),rng.randrange(65536))
    edges += [(vertex(),vertex(),vertex(),rng.randrange(65536)) for _ in range(12)]
    deg = ((0,0,0),(1,1,5),(2,2,10),1)
    tied = quad(0,0,16,16,65535,33)+quad(0,0,16,16,65535,40)
    layers = [tri for layer in (4,3,2,1)
              for tri in quad(0,0,640,480,layer*10000,layer*0x2000)]
    cases = [(region,0,1200),(region,0,1200),(region,0,300),(region,1,1200),
             (moving,0,309),([],0,300),([],0,9),([],0,0),([],2,1200),
             (edges,1,1200),([deg]*60+tied,1,1200),([],3,1200),
             (layers,0,1200),([],2,1200)]
    out = Path("build/sim")
    out.mkdir(exist_ok=True, parents=True)
    with (out/"tiles.txt").open("w") as trace:
        for i,(tris,flags,tiles) in enumerate(cases):
            clear = 0x1234 if flags&2 else 0x2222
            print(len(tris),clear,flags&1,tiles,file=trace)
            for a,b,c,col in tris:
                print(*a,*b,*c,col,file=trace)
            pixels = render(tris,clear)
            print(f"frame {i} reference CRC {image_crc(pixels):08x}")
            (out/f"frame{i}.hex").write_text("".join(
                f"{hi:04x}{lo:04x}\n" for lo,hi in zip(pixels[::2],pixels[1::2])))
        print(-1,0,0,0,file=trace)


if __name__=="__main__":
    generate()
