#ifndef SCENE_H
#define SCENE_H
#include "accelerator_protocol.h"

typedef struct {
    triangle_t triangles[8];
    unsigned count;
    uint16_t clear;
} scene_t;
void scene_build(scene_t *scene, char mode, uint32_t frame);
#endif
