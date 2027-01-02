#include <stdio.h>
#include <stdlib.h>
#include <string.h>
char *css_older(const char *s, size_t n, size_t *got);
static int bad; static void t(const char *a, const char *w) { size_t n; char *x = malloc(strlen(a) + 1); memcpy(x, a, strlen(a)); char *r = css_older(x, strlen(a), &n); if (n != strlen(w) || memcmp(r, w, n)) { bad = 1; printf("from   %s\nwanted %s\ngot    %.*s\n", a, w, (int)n, r); } free(r); free(x); }
int main(int c, char **v) {
    t("a{inset-inline-start:50%}", "a{left:50%}"); t("a{ margin-inline : 1px 2px !important ; color:red}", "a{ margin-left:1px!important ;margin-right:2px!important ; color:red}"); t("a{padding-inline:calc(1px + 2px)}", "a{padding-left:calc(1px + 2px);padding-right:calc(1px + 2px)}");
    t("a{inset:0}", "a{top:0;right:0;bottom:0;left:0}"); t("a{inset:1px 2px auto}", "a{top:1px;right:2px;bottom:auto;left:2px}"); t("a{border-inline-start:1px solid red;border-inline-end-width:2px;border-block:0}", "a{border-left:1px solid red;border-right-width:2px;border-top:0;border-bottom:0}");
    t("b:hover{min-inline-size:4px}@media (min-width:3px){p:not(.x) i{margin-block-start:2em}}", "b:hover{min-width:4px}@media (min-width:3px){p:not(.x) i{margin-top:2em}}"); t("a{background:url(data:x;inset:0)}/* a{inset:0} */b{content:\"{inset:0}\"}", "a{background:url(data:x;inset:0)}/* a{inset:0} */b{content:\"{inset:0}\"}");
    t("a{--inset:0;margin:0;display:inline-block;box-shadow:inset 0 0 1px red}", "a{--inset:0;margin:0;display:inline-block;box-shadow:inset 0 0 1px red}"); t("i:hover,p:hover b{inset:0;}", "i:hover,p:hover b{top:0;right:0;bottom:0;left:0;}"); t("margin-inline", "margin-inline"); t("a{inset:", "a{inset:"); t("a{x:'\\", "a{x:'\\"); t("a{x:url(\\", "a{x:url(\\"); t("a{inset:\"\\", "a{inset:\"\\"); t("", ""); t("/*", "/*"); t("a{border-start-start-radius:3px}", "a{border-top-left-radius:3px}");
    if (c > 1) { FILE *f = fopen(v[1], "rb"); static char x[4 << 20]; size_t n = fread(x, 1, sizeof x, f), g; char *y = malloc(n); memcpy(y, x, n); char *r = css_older(y, n, &g); fwrite(r, 1, g, stdout); return bad; }
    srand(1); const char *w[] = {"a", "{", "}", ";", ":", "inset", "margin-inline", "(", ")", "'", "\"", "\\", "/*", "*/", " ", "!", "1px", "border-block"}; for (int k = 0; k < 200000; k++) { char x[400]; int n = 0; for (int i = rand() % 25; i--;) n += sprintf(x + n, "%s", w[rand() % 18]); char *y = malloc(n ? n : 1); memcpy(y, x, n); size_t g; free(css_older(y, n, &g)); free(y); }
    if (!bad) puts("css: all right"); return bad;
}
