// webp.c: iOS 10 cannot read WebP pictures, which many sites send to everybody now. They become PNG on the way in.
// GPL-2.0-or-later, see LICENSE
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <zlib.h>
#include <webp/decode.h>
#include <webp/demux.h>
int is_webp(const void *p, size_t n) { const char *b = p; return n >= 12 && !memcmp(b, "RIFF", 4) && !memcmp(b + 8, "WEBP", 4); }
static uint8_t *be(uint8_t *o, uint32_t v) { o[0] = v >> 24; o[1] = v >> 16; o[2] = v >> 8; o[3] = v; return o + 4; }
static uint8_t *chunk(uint8_t *o, const char *type, const void *d, uint32_t n) { o = be(o, n); uint8_t *s = o; memcpy(o, type, 4); if (n && o + 4 != d) memcpy(o + 4, d, n); return be(o + 4 + n, (uint32_t)crc32(0, s, n + 4)); }
// a moving picture becomes its first image. 0: not readable. The caller frees it.
void *webp_to_png(const void *data, size_t size, size_t *got) {
    WebPBitstreamFeatures f; if (WebPGetFeatures(data, size, &f) != VP8_STATUS_OK || f.width < 1 || f.height < 1 || (uint64_t)f.width * f.height > 16000000) return 0;
    int w = f.width, h = f.height, c = f.has_alpha || f.has_animation ? 4 : 3; size_t row = (size_t)w * c; uint8_t *px = malloc(row * h), *out = 0, *line = 0; if (!px) return 0;
    if (f.has_animation) {
        WebPData d = {data, size}; WebPAnimDecoderOptions o; WebPAnimDecoderOptionsInit(&o); o.color_mode = MODE_RGBA; WebPAnimDecoder *a = WebPAnimDecoderNew(&d, &o); uint8_t *im; int t, ok = a && WebPAnimDecoderGetNext(a, &im, &t); if (ok) memcpy(px, im, row * h);
        WebPAnimDecoderDelete(a); if (!ok) goto no;
    } else if (!(c == 4 ? WebPDecodeRGBAInto(data, size, px, row * h, (int)row) : WebPDecodeRGBInto(data, size, px, row * h, (int)row))) goto no;
    z_stream z; memset(&z, 0, sizeof z); if (deflateInit(&z, 1) != Z_OK) goto no;
    size_t room = deflateBound(&z, (row + 1) * h) + 128; out = malloc(room); line = malloc(row + 1); if (!out || !line) { deflateEnd(&z); free(out); out = 0; goto no; }
    memcpy(out, "\x89PNG\r\n\x1a\n", 8); uint8_t head[13]; be(head, w); be(head + 4, h); memcpy(head + 8, c == 4 ? "\x08\x06\0\0" : "\x08\x02\0\0", 5); uint8_t *p = chunk(out + 8, "IHDR", head, 13);
    z.next_out = p + 8; z.avail_out = (uInt)(room - (z.next_out - out) - 32); int r = Z_OK;
    for (int y = 0; y < h && r == Z_OK; y++) {   // each line as the difference to the pixel at its left: smaller
        uint8_t *s = px + row * y; line[0] = 1; memcpy(line + 1, s, c); for (size_t x = c; x < row; x++) line[x + 1] = s[x] - s[x - c];
        z.next_in = line; z.avail_in = (uInt)(row + 1); r = deflate(&z, y == h - 1 ? Z_FINISH : Z_NO_FLUSH);
    }
    uint32_t n = (uint32_t)z.total_out; deflateEnd(&z); if (r != Z_STREAM_END) { free(out); out = 0; goto no; }
    p = chunk(p, "IDAT", p + 8, n); p = chunk(p, "IEND", 0, 0); *got = p - out;
no: free(line); free(px); return out;
}
