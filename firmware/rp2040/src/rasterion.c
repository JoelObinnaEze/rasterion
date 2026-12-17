#include "accelerator_link.h"
#include "scene.h"
#include "pico/stdlib.h"
#include <stdio.h>
#include <string.h>

static uint8_t status[SNAPSHOT_BYTES], sequence;
static accel_link_t link;
static uint32_t field(int offset, int width) {
    uint32_t value=0;
    for (int i=0; i<width; ++i) value |= (uint32_t)status[offset+i] << (8*i);
    return value;
}

static bool send(uint8_t op, const scene_t *s, bool full, const triangle_t *t) {
    uint8_t packet[ACCEL_PACKET_MAX_SIZE];
    size_t n=accel_frame(packet,sizeof packet,++sequence,op,s->clear,full,t);
    return accel_link_emit(&link,packet,n);
}

static bool submit(const scene_t *s,bool full) {
    uint32_t swaps=field(24,4);
    if (!send(ACCEL_BEGIN,s,full,NULL)) return false;
    for (unsigned i=0; i<s->count; ++i)
        if (!send(ACCEL_TRIANGLE,s,full,&s->triangles[i])) return false;
    if (!send(ACCEL_END,s,full,NULL)) return false;
    absolute_time_t timeout=make_timeout_time_ms(500);
    do {
        if (!accel_snapshot(status) || field(6,2) || status[46]) return false;
        if (status[3]==sequence && status[4]) return false;
        if (status[5]==sequence && field(24,4)==swaps+1)
            return status[2]==sequence && status[8]==s->count;
    } while (!time_reached(timeout));
    return false;
}

int main(void) {
    stdio_init_all();
    accel_link_init(&link);
    // Poll independently of READY. Check packed startup color bars before drawing.
    while (!accel_snapshot(status) || !(status[1]&16) ||
           (!field(24,4) && field(40,4)!=0xe6c240fbu)) {
        printf("# waiting for V2 color bars, CRC %08lx\n",(unsigned long)field(40,4));
        sleep_ms(250);
    }
    printf("# boot CRC %08lx\n",(unsigned long)field(40,4));
    char mode='m';
    bool full=false, paused=false;
    uint32_t frame=0;
    for (;;) {
        int key=getchar_timeout_us(0);
        if (key=='p') paused=true;
        if (key>0 && key<=127 && strchr("mMrRqQlLvVsS",key)) {
            paused=false;
            full=key<'a';
            mode=(char)(key|32);
            frame=0;
        }
        if (paused) {
            // No render commands. Observe the unchanged front bank over
            // several refreshes and reread the same snapshot within a refresh.
            if (accel_snapshot(status)) {
                printf("# hold swaps=%lu seq=%u blank=%lu crc=%08lx uf=%lu err=%lu mem=%u\n",
                    (unsigned long)field(24,4),status[45],(unsigned long)field(52,4),
                    (unsigned long)field(40,4),(unsigned long)field(36,4),
                    (unsigned long)field(6,2),status[46]);
            }
            sleep_ms(4);
            continue;
        }
        if (frame==0)
            puts("mode,full,frame,us,elapsed_us,seq,swaps,triangles,input_bytes,cycles,delay,tiles,skipped,bytes,reads,min_fifo,peak,underflows,errors,memory_error,crc_seq,crc,vblanks,swap_tick,done_tick");
        uint32_t start=time_us_32();
        scene_t s;
        scene_build(&s,mode,frame);
        if (!submit(&s,full)) {
            printf("# failed seq=%u accepted=%u executed=%u error=%u protocol=%lu memory=%u\n",
                   sequence,status[2],status[3],status[4],(unsigned long)field(6,2),status[46]);
            if (status[1]&1) send(ACCEL_ABORT,&s,false,NULL);
            sleep_ms(500);
            if (accel_snapshot(status)) sequence=status[2];
            continue;
        }
        uint32_t now=time_us_32();
        printf("%c,%u,%lu,%lu,%lu,%u",mode,(unsigned)full,(unsigned long)frame,
               (unsigned long)now,(unsigned long)(now-start),sequence);
        uint32_t tiles=field(15,2);
        uint32_t values[]={field(24,4),status[8],field(9,2),field(11,4),field(56,4),
            tiles,1200-tiles,field(17,3),field(28,4),field(32,2),field(34,2),
            field(36,4),field(6,2),status[46],status[45],field(40,4),field(52,4),
            field(48,4),field(20,4)};
        for (unsigned i=0; i<sizeof values/sizeof values[0]; ++i)
            printf(",%lu",(unsigned long)values[i]);
        putchar('\n');
        ++frame;
    }
}
