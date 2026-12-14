#pragma once
#include <stdint.h>
void elf_begin(void);
void elf_end(void);
void elf_pause(int active);
void elf_input(int type, int a, int b, int c);
int elf_run(int engine, const char *game, const char *save, const char *font,
            const char *id, int width, int height, int encoding, const char *log);
// Returns an owned BGRA8 snapshot, or NULL if there is no new frame.
void *elf_frame(int *width, int *height);
void elf_archive_init(void);
int elf_unpack(const char *source, const char *destination, int64_t budget);
int elf_zip(const char *source, const char *destination);
