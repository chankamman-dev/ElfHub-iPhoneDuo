#include "Bridge.h"
#include "hook.h"
#include "ai6_runtime.h"
#include "ai5_android.h"
#include <pthread.h>
#include <stdlib.h>
#include <unistd.h>
#include <limits.h>
#include <string.h>

extern int elf_ai5_main(int argc, char **argv);
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static atomic_bool stopped, paused;
static bool suspended;
static void *pending;
static int fw, fh;
typedef struct { int type, a, b, c; } Command;
static Command commands[512];
static int head, count;
static const SDL_Keycode keys[] = {
    SDLK_RETURN, SDLK_ESCAPE, SDLK_UP, SDLK_DOWN, SDLK_LEFT, SDLK_RIGHT,
    SDLK_LCTRL, SDLK_SPACE, SDLK_PAGEUP, SDLK_PAGEDOWN, SDLK_LSHIFT, SDLK_s, SDLK_l
};

void elf_begin(void) {
    atomic_store(&stopped,false);
    atomic_store(&paused,false);
    suspended = false;
    pthread_mutex_lock(&lock);
    head = count = 0;
    free(pending);
    pending = NULL;
    pthread_mutex_unlock(&lock);
}
void elf_end(void) { atomic_store(&stopped,true); }
void elf_pause(int active) { atomic_store(&paused,active!=0); }
void elf_input(int type, int a, int b, int c) {
    pthread_mutex_lock(&lock);
    int last = (head+count+511)%512;
    if (count && type == 0 && commands[last].type == 0)
        commands[last] = (Command){type,a,b,c};
    else if (count < 512)
        commands[(head+count++)%512] = (Command){type,a,b,c};
    pthread_mutex_unlock(&lock);
}
static bool pop(Command *cmd) {
    pthread_mutex_lock(&lock);
    bool ok = count > 0;
    if (ok) {
        *cmd = commands[head];
        head = (head+1)%512;
        count--;
    }
    pthread_mutex_unlock(&lock);
    return ok;
}

static void publish(void *data,int w,int h) {
    pthread_mutex_lock(&lock);
    free(pending);
    pending = data;
    fw = w; fh = h;
    pthread_mutex_unlock(&lock);
}
void *elf_frame(int *w,int *h) {
    pthread_mutex_lock(&lock);
    void *data = pending;
    pending = NULL;
    *w = fw; *h = fh;
    pthread_mutex_unlock(&lock);
    return data;
}

// SDL never owns a UIWindow. Preserve software-rendered fades, overlays and menu output.
void elf_present(SDL_Renderer *r) {
    int w,h;
    if (!SDL_GetRendererOutputSize(r,&w,&h) && w>0 && h>0 && w<=4096 && h<=4096) {
        void *p = malloc((size_t)w*h*4);
        if (p && !SDL_RenderReadPixels(r,NULL,SDL_PIXELFORMAT_ARGB8888,p,w*4))
            publish(p,w,h);
        else free(p);
    }
    SDL_RenderPresent(r);
}

static void pump(void) {
    SDL_Event e = {0};
    if (atomic_load(&stopped)) {
        atomic_store(&g_ai5_quit_requested,true);
        e.type = SDL_QUIT;
        SDL_PushEvent(&e);
        return;
    }
    bool wantPause = atomic_load(&paused);
    if (suspended != wantPause) {
        suspended = wantPause;
        e.type = suspended ? SDL_APP_WILLENTERBACKGROUND : SDL_APP_DIDENTERFOREGROUND;
        SDL_PushEvent(&e);
    }
    Command x;
    while (pop(&x)) {
        memset(&e,0,sizeof e);
        if (x.type <= 2) {
            ai5_touch_set_pos(x.a,x.b);
            e.type = x.type == 0 ? SDL_FINGERMOTION : x.type == 1 ? SDL_FINGERDOWN : SDL_FINGERUP;
            e.tfinger.fingerId = e.tfinger.touchId = 1;
            e.tfinger.x = (x.a+0.5f)/SDL_max(fw,1);
            e.tfinger.y = (x.b+0.5f)/SDL_max(fh,1);
            e.tfinger.pressure = x.c < 0 ? -1 : x.type == 2 ? 0 : 1;
        } else if (x.type == 3 && (unsigned)x.a < SDL_arraysize(keys)) {
            e.type = x.b ? SDL_KEYDOWN : SDL_KEYUP;
            e.key.keysym.sym = keys[x.a];
            e.key.keysym.scancode = SDL_GetScancodeFromKey(keys[x.a]);
            e.key.state = x.b ? SDL_PRESSED : SDL_RELEASED;
        } else if (x.type == 4 && x.a == 0) {
            atomic_store(&g_ai5_skip_active,!atomic_load(&g_ai5_skip_active));
            continue;
        } else if (x.type == 5) {
            e.type = SDL_MOUSEWHEEL; e.wheel.y = x.a;
        } else continue;
        SDL_PushEvent(&e);
    }
}
int elf_poll(SDL_Event *e) { pump(); return SDL_PollEvent(e); }
int elf_wait(SDL_Event *e,int ms) { pump(); return SDL_WaitEventTimeout(e,ms); }

static void dispatch_ai6(Ai6Runtime *rt,Command x) {
    switch (x.type) {
        case 0: ai6_runtime_mouse_move(rt,x.a,x.b); break;
        case 1: case 2: ai6_runtime_mouse_button(rt,1,x.type==1,x.a,x.b); break;
        case 3: if ((unsigned)x.a < SDL_arraysize(keys)) ai6_runtime_key(rt,keys[x.a],x.b); break;
        case 4: switch (x.a) {
            case 0: ai6_runtime_toggle_skip(rt); break;
            case 1: ai6_runtime_toggle_auto(rt); break;
            case 2: ai6_runtime_open_backlog(rt); break;
            case 3: ai6_runtime_open_save(rt,1); break;
            case 4: ai6_runtime_open_save(rt,0); break;
            case 5: ai6_runtime_quick_save(rt); break;
            case 6: ai6_runtime_quick_load(rt); break;
            case 7: ai6_runtime_open_config(rt); break;
            case 8: ai6_runtime_return_title(rt); break;
            case 9: ai6_runtime_set_speed(rt,x.b); break;
        } break;
        case 5: ai6_runtime_mouse_wheel(rt,x.a); break;
        case 6: ai6_runtime_mouse_button(rt,3,1,x.a,x.b); break;
    }
}
static int run6(Ai6Runtime *rt) {
    if (!rt) return -1;
    Uint32 last = SDL_GetTicks();
    int status = 0;
    bool first = true;
    while (!atomic_load(&stopped)) {
        bool pause = atomic_load(&paused);
        if (pause != suspended) {
            suspended = pause;
            if (rt->audio) ai6_audio_pause_all(rt->audio,pause);
            last = SDL_GetTicks();
        }
        if (pause) { SDL_Delay(25); continue; }
        Command x;
        while (pop(&x)) dispatch_ai6(rt,x);
        Uint32 now = SDL_GetTicks();
        status = ai6_runtime_tick(rt,SDL_min(now-last,100));
        if (status) break;
        last = now;
        if ((rt->screen_dirty || first) && rt->screen.bgra) {
            size_t size = (size_t)rt->screen.w*rt->screen.h*4;
            void *p = malloc(size);
            if (p) {
                publish(memcpy(p,rt->screen.bgra,size),rt->screen.w,rt->screen.h);
                rt->screen_dirty = 0; first = false;
            }
        }
        Uint32 elapsed = SDL_GetTicks()-now;
        if (elapsed < 16) SDL_Delay(16-elapsed);
    }
    ai6_runtime_destroy(rt);
    return status<0 ? status : 0;
}
int elf_run(int engine,const char *game,const char *save,const char *font,
            const char *id,int w,int h,int encoding,const char *log) {
    char cwd[PATH_MAX];
    if (!getcwd(cwd,sizeof cwd)) return -1;
    SDL_SetMainReady();
    SDL_setenv("SDL_VIDEODRIVER","dummy",1);
    SDL_SetHint(SDL_HINT_RENDER_DRIVER,"software");
    setenv("ELFHUB_CRASH_LOG_PATH",log,1);
    int result = -1;
    if (engine == 5) {
        const char *enc[] = {"auto","cp936","cp932","utf8"};
        const char *args[] = {"ElfHub","--game-dir",game,"--save-dir",save,"--font",font,
                              "--encoding",enc[encoding&3],"--controller-disable","--game-id",id,NULL};
        result = elf_ai5_main(12,(char **)args);
    } else if (SDL_Init(SDL_INIT_TIMER|SDL_INIT_EVENTS)==0) {
        SDL_InitSubSystem(SDL_INIT_AUDIO);
        result = run6(ai6_runtime_create_ex(game,save,font,encoding,0,id,w,h));
    }
    SDL_Quit();
    chdir(cwd);
    unsetenv("ELFHUB_CRASH_LOG_PATH");
    return result;
}
