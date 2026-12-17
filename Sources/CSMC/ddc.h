#ifndef COREWISE_DDC_H
#define COREWISE_DDC_H
#include <stdint.h>
#include <stdbool.h>
#include <CoreGraphics/CoreGraphics.h>

/// 외부 모니터 DDC/CI (VCP 0x10 = 밝기, 0x12 = 대비). Intel: IOFramebuffer I2C, Apple Silicon: IOAVService.
bool ddc_write(CGDirectDisplayID display, int externalIndex, uint8_t vcp, uint16_t value);
bool ddc_read(CGDirectDisplayID display, int externalIndex, uint8_t vcp, uint16_t *current, uint16_t *max);
#endif
