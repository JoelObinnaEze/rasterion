#include "scene.h"

// Deterministic Q10 rotations with orthographic projection.
static const int sine[64] = {
    0, 100, 200, 297, 392, 483, 569, 650, 724, 792, 851, 903, 946, 980, 1004, 1019,
    1024, 1019, 1004, 980, 946, 903, 851, 792, 724, 650, 569, 483, 392, 297, 200, 100,
    0, -100, -200, -297, -392, -483, -569, -650, -724, -792, -851, -903, -946, -980, -1004, -1019,
    -1024, -1019, -1004, -980, -946, -903, -851, -792, -724, -650, -569, -483, -392, -297, -200, -100,
};

static void mesh(scene_t *s, unsigned phase, int side) {
    static const int points[][3] = {{-85,-75,-66},{85,75,-66},{85,-75,66},{-85,75,66}};
    static const int face[][3] = {{0,1,2},{0,2,3},{0,3,1},{1,3,2}};
    static const uint16_t colors[][4] = {
        {0x063e,0x0436,0x47ff,0x0250}, {0xfd00,0xfb61,0xff2b,0xc128}
    };
    vertex_t v[4];
    const int sy=sine[phase&63], cy=sine[(phase+16)&63];
    const int sx=sine[(phase/2+5)&63], cx=sine[(phase/2+21)&63];
    for (int i=0; i<4; ++i) {
        int x=points[i][0], y=points[i][1], z=points[i][2];
        int u=(cy*x+sy*z)/64, w=(cy*z-sy*x)/64;
        int h=(cx*16*y-sx*w)/1024, d=(sx*16*y+cx*w)/1024;
        v[i]=(vertex_t){(side ? 360 : 280)*16+u, 240*16+h, 32768+d*10+side*117};
    }
    for (int i=0; i<4; ++i)
        s->triangles[s->count++]=(triangle_t){
            {v[face[i][0]],v[face[i][1]],v[face[i][2]]},colors[side][i]};
}

static void quad(scene_t *s,int x,int y,int w,int h,int z,uint16_t color) {
    vertex_t a={16*x,16*y,z}, b={16*(x+w),16*y,z};
    vertex_t c={16*(x+w),16*(y+h),z}, d={16*x,16*(y+h),z};
    s->triangles[s->count++]=(triangle_t){{a,b,c},color};
    s->triangles[s->count++]=(triangle_t){{a,d,c},color+1};
}

void scene_build(scene_t *s, char mode, uint32_t frame) {
    s->count=0;
    s->clear=0x2222;
    switch (mode) {
    case 'q': quad(s,0,0,320,240,65535,0xf800); break;
    case 'l':
        for (int i=4; i>0; --i)
            quad(s,0,0,640,480,i*10000,(uint16_t)(frame*31+i*0x2000));
        break;
    case 'v':
        s->clear=(frame&32) ? 0x0010 : 0x0800;
        quad(s,(frame*17)%510,(frame*7)%350,128,128,80,0x07e0);
        break;
    case 's': {
        uint32_t random=3758u+frame;
        for (int i=0; i<4; ++i) {
            random=1664525u*random+1013904223u;
            quad(s,random%241,(random>>16)%161,400,320,600-i*100,random>>8);
        }
        break;
    }
    default:
        s->clear=0x0884;
        mesh(s,frame%128,0);
        mesh(s,127-frame%128,1);
        if (mode=='r') {
            for (int i=0; i<4; ++i) {
                triangle_t tmp=s->triangles[i];
                s->triangles[i]=s->triangles[7-i];
                s->triangles[7-i]=tmp;
            }
        }
    }
}
