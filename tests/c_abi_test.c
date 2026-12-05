/* SPDX-License-Identifier: Apache-2.0
 * Copyright (c) 2026 buntatoes
 *
 * C-ABI parity test verifying libtonic.so exports from Tonic D prototype.
 */
#include <assert.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern const char *tonic_version(void);
extern uint32_t tonic_sample_rate(void);
extern int tonic_synthesize_pcm16(const char *text, int32_t rate, uint16_t volume,
                                  int16_t **out_samples, size_t *out_count);
extern void tonic_free_pcm16(int16_t *ptr, size_t count);

int main(void) {
    assert(strcmp(tonic_version(), "0.1.0-dev") == 0);
    assert(tonic_sample_rate() == 22050u);

    int16_t *samples = NULL;
    size_t count = 0;
    assert(tonic_synthesize_pcm16("Systems online.", 0, 100, &samples, &count) == 0);
    assert(samples != NULL);
    assert(count > 2000);
    tonic_free_pcm16(samples, count);
    puts("tonic C-ABI parity OK");
    return 0;
}
