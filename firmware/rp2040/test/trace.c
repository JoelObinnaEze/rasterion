#include "scene.h"
#include <stdio.h>
#include <stdlib.h>
int main(int argc,char **argv) {
    if (argc!=3) return 1;
    scene_t s;
    scene_build(&s,argv[1][0],(uint32_t)strtoul(argv[2],NULL,0));
    printf("%u\n",s.clear);
    for (unsigned i=0;i<s.count;++i) {
        for (unsigned j=0;j<3;++j) {
            vertex_t v=s.triangles[i].v[j];
            printf("%d %d %u ",v.x,v.y,v.z);
        }
        printf("%u\n",s.triangles[i].color);
    }
    return 0;
}
