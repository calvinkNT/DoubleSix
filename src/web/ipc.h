// ipc.h: what the app (32-bit, iOS 6) and the engine (64-bit, iOS 10) say to each other, over a socket. The picture is in a file both have mapped.
// GPL-2.0-or-later, see LICENSE
#include <stdint.h>
typedef struct { uint32_t magic, type; int32_t a, b, c, d; uint32_t len; } Msg;   // then len bytes of text
#define MAGIC 0x36495344u
#define MAXTEXT (1u << 20)
#define FB_PATH "/private/var/mobile/Library/Caches/doublesix_web.fb"
#define LOG_PATH "/private/var/mobile/Library/Logs/doublesix_web.log"
enum { M_SIZE = 1,   // app: the view is a x b points, c: pixels in a point
       M_LOAD, M_BACK, M_FORWARD, M_RELOAD, M_STOP,
       M_SCROLL,     // app: to a, b
       M_TAP,        // app: at a, b in the view
       M_SHOWN,      // app: has taken the picture
       M_PAUSE,      // app: a: 1 it is in the background, 0 it is back
       M_MEMORY,     // app: memory is low
       M_READY = 100, M_PICTURE,   // engine: picture of a x b pixels, for scroll position c, d
       M_PAGE,       // engine: the page is a x b points, c: bits loading 1, can go back 2, forward 4; text: address \n title
       M_SAY,      // engine: something to tell the user
       M_SCROLLED };   // engine: the page has scrolled itself to a, b
