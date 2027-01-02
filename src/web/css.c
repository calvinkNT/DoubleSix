// css.c: newer names in style sheets that iOS 10 does not know and leaves out: margin-inline-start, inset, ... They get the older names that mean the same on a page read from left to right.
// GPL-2.0-or-later, see LICENSE
#include <stdlib.h>
#include <string.h>
#include <strings.h>
typedef struct { char *p; size_t n, room; } Buf;
static void put(Buf *b, const char *s, size_t n) { if (b->n + n + 1 > b->room) { char *t = realloc(b->p, b->room = (b->n + n + 1) * 3 / 2); if (!t) abort(); b->p = t; } memcpy(b->p + b->n, s, n); b->n += n; }
#define PUT(s) put(b, s, strlen(s))
static const char *const one[][2] = {{"inset-inline-start", "left"}, {"inset-inline-end", "right"}, {"inset-block-start", "top"}, {"inset-block-end", "bottom"}, {"inline-size", "width"}, {"block-size", "height"}, {"min-inline-size", "min-width"}, {"max-inline-size", "max-width"},
    {"min-block-size", "min-height"}, {"max-block-size", "max-height"}, {"border-start-start-radius", "border-top-left-radius"}, {"border-start-end-radius", "border-top-right-radius"}, {"border-end-start-radius", "border-bottom-left-radius"}, {"border-end-end-radius", "border-bottom-right-radius"}};
static const char *const side[][3] = {{"inline-start", "left", 0}, {"inline-end", "right", 0}, {"block-start", "top", 0}, {"block-end", "bottom", 0}, {"inline", "left", "right"}, {"block", "top", "bottom"}};
static int is(const char *s, size_t n, const char *w) { return strlen(w) == n && !strncasecmp(s, w, n); }
// the parts of a value, by spaces outside brackets. !important is not one of them.
static int parts(const char *v, size_t n, const char **p, size_t *z, size_t *bang) {
    int c = 0, d = 0; size_t i = 0; *bang = n; for (size_t k = 0; k < n; k++) if (v[k] == '!') { *bang = n = k; break; }
    while (i < n) { while (i < n && strchr(" \t\r\n", v[i])) i++; if (i >= n) break; size_t s = i; while (i < n && (d || !strchr(" \t\r\n", v[i]))) { if (v[i] == '(') d++; if (v[i] == ')') d--; i++; } if (c == 4) return 0; p[c] = v + s; z[c++] = i - s; }
    return c;
}
static void decl(Buf *b, const char *a, const char *name, size_t nz, const char *z) { PUT(a); put(b, name, nz); PUT(z); PUT(":"); }
static int pair(Buf *b, const char *pre, size_t pn, const char *l, const char *r, const char *post, const char *v, size_t n) {   // one or two parts become two declarations
    const char *p[4]; size_t z[4], bang; int c = parts(v, n, p, z, &bang); if (c < 1 || c > 2) return 0;
    for (int k = 0; k < 2; k++) { if (k) PUT(";"); put(b, pre, pn); PUT(k ? r : l); PUT(post); PUT(":"); int q = c == 2 ? k : 0; put(b, p[q], z[q]); put(b, v + bang, n - bang); } return 1;
}
static int newer(Buf *b, const char *s, size_t n, const char *v, size_t vn) {   // writes name and value in the older way, or nothing
    for (size_t i = 0; i < sizeof one / sizeof *one; i++) if (is(s, n, one[i][0])) { decl(b, one[i][1], "", 0, ""); put(b, v, vn); return 1; }
    if (is(s, n, "inset")) { const char *p[4]; size_t z[4], bang; int c = parts(v, vn, p, z, &bang); if (!c) return 0; static const char *const t[] = {"top", "right", "bottom", "left"}; int w[] = {0, c > 1, c > 2 ? 2 : 0, c > 3 ? 3 : c > 1}; for (int k = 0; k < 4; k++) { if (k) PUT(";"); PUT(t[k]); PUT(":"); put(b, p[w[k]], z[w[k]]); put(b, v + bang, vn - bang); } return 1; }
    if (is(s, n, "inset-inline")) return pair(b, "", 0, "left", "right", "", v, vn);
    if (is(s, n, "inset-block")) return pair(b, "", 0, "top", "bottom", "", v, vn);
    size_t pn = n > 7 && !strncasecmp(s, "margin-", 7) ? 7 : n > 8 && !strncasecmp(s, "padding-", 8) ? 8 : n > 7 && !strncasecmp(s, "border-", 7) ? 7 : 0; if (!pn) return 0;
    for (int i = 0; i < 6; i++) {
        size_t k = strlen(side[i][0]); if (n < pn + k || strncasecmp(s + pn, side[i][0], k)) continue;
        const char *rest = s + pn + k; size_t rn = n - pn - k; char post[8] = ""; if (rn) { if (*s != 'b' || !(is(rest, rn, "-width") || is(rest, rn, "-style") || is(rest, rn, "-color"))) continue; memcpy(post, rest, rn); post[rn] = 0; }
        if (!side[i][2]) { put(b, s, pn); PUT(side[i][1]); PUT(post); PUT(":"); put(b, v, vn); return 1; }
        if (*s == 'b' && !rn) { put(b, s, pn); PUT(side[i][1]); PUT(":"); put(b, v, vn); PUT(";"); put(b, s, pn); PUT(side[i][2]); PUT(":"); put(b, v, vn); return 1; }   // border-inline: one value for both
        return pair(b, s, pn, side[i][1], side[i][2], post, v, vn);
    }
    return 0;
}
char *css_older(const char *s, size_t n, size_t *got) {   // the caller frees it
    Buf bb = {malloc(n + 1024), 0, n + 1024}, *b = &bb; if (!bb.p) return 0; size_t i = 0, done = 0; int start = 1;
    while (i < n) {
        char c = s[i];
        if (c == '/' && i + 1 < n && s[i + 1] == '*') { i += 2; while (i + 1 < n && !(s[i] == '*' && s[i + 1] == '/')) i++; i = i + 2 < n ? i + 2 : n; continue; }
        if (c == '"' || c == '\'') { for (i++; i < n && s[i] != c; i++) if (s[i] == '\\') i++; i = i < n ? i + 1 : n; start = 0; continue; }
        if (c == '(') { int d = 0; char q = 0; for (; i < n; i++) { if (q) { if (s[i] == '\\') i++; else if (s[i] == q) q = 0; } else if (s[i] == '"' || s[i] == '\'') q = s[i]; else if (s[i] == '\\') i++; else if (s[i] == '(') d++; else if (s[i] == ')' && !--d) { i++; break; } } if (i > n) i = n; start = 0; continue; }
        if (c == '{' || c == ';' || c == '}') { start = 1; i++; continue; }
        if (strchr(" \t\r\n", c)) { i++; continue; }
        if (!start || !strchr("imbpIMBP", c)) { start = 0; i++; continue; }
        start = 0; size_t a = i; while (i < n && ((s[i] | 32) >= 'a' && (s[i] | 32) <= 'z' || s[i] == '-')) i++; size_t e = i; while (i < n && strchr(" \t\r\n", s[i])) i++; if (i >= n || s[i] != ':') { i = e > a ? e : a + 1; continue; }
        size_t v = i + 1, j = v; int d = 0; char q = 0; for (; j < n; j++) { if (q) { if (s[j] == '\\') j++; else if (s[j] == q) q = 0; } else if (s[j] == '"' || s[j] == '\'') q = s[j]; else if (s[j] == '(') d++; else if (s[j] == ')') d--; else if (d <= 0 && strchr(";{}", s[j])) break; }
        if (j > n) j = n; if (j < n && s[j] == '{') continue;   // a rule for a:hover or the like
        put(b, s + done, a - done); done = !q && newer(b, s + a, e - a, s + v, j - v) ? j : a; i = j;
    }
    put(b, s + done, n - done); *got = b->n; return b->p;
}
