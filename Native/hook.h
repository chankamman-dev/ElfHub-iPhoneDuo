#pragma once
#include <SDL.h>
void elf_present(SDL_Renderer *);
int elf_poll(SDL_Event *);
int elf_wait(SDL_Event *, int);
