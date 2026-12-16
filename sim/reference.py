"""Independent linear RGB565 reference. Coordinates are signed sixteenths."""
from zlib import crc32
import struct


def edge(a, b, x, y):
    return (b[0]-a[0])*(y-a[1]) - (b[1]-a[1])*(x-a[0])


def inclusive(a, b):
    return b[1] < a[1] or (b[1] == a[1] and b[0] > a[0])


def render(triangles, clear, width=640, height=480):
    pixels = [clear] * (width * height)
    depth = [65536] * len(pixels)
    for a, b, c, color in triangles:
        area = edge(a, b, *c[:2])
        if not area:
            continue
        if area < 0:
            b, c, area = c, b, -area
        edges = [(b,c), (c,a), (a,b)]
        limits = [0 if inclusive(u,v) else 1 for u,v in edges]

        def numerator(x, y):
            return sum(p[2]*edge(u,v,x,y) for p,(u,v) in zip((a,b,c), edges))

        def q12(n):
            return (-1 if n < 0 else 1) * ((abs(n) << 12) // area)

        start = numerator(8,8)
        z0 = q12(start)
        dx = q12(numerator(24,8) - start)
        dy = q12(numerator(8,24) - start)
        xs, ys, _ = zip(a,b,c)
        for y in range(max(0,(min(ys)+7)//16), min(height,(max(ys)+8)//16)):
            for x in range(max(0,(min(xs)+7)//16), min(width,(max(xs)+8)//16)):
                if any(edge(u,v,16*x+8,16*y+8) < limit
                       for (u,v),limit in zip(edges, limits)):
                    continue
                z = max(0, min(65535, (z0 + x*dx + y*dy) >> 12))
                i = y*width+x
                if z < depth[i]:
                    depth[i], pixels[i] = z, color
    return pixels


def image_crc(pixels):
    return crc32(struct.pack(f"<{len(pixels)}H", *pixels))
