/* Fuzz LCUI's CSS parser (lib/css) the way ui_load_css_string()/ui_load_css_file() feed it,
 * then match a selector taken from the input against the parsed rules (css_select_style ->
 * css_selector_node_get_name_list, the selector full-name builder). */
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <css.h>
#include <yutil.h>

int LLVMFuzzerInitialize(int *argc, char ***argv)
{
        (void)argc; (void)argv;
        logger_set_level(LOGGER_LEVEL_OFF);
        return 0;
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
        char *str, *nl, buff[512];
        size_t len, off, n;
        const char *cur;
        css_parser_t *parser;
        css_selector_t *s;

        str = malloc(size + 1);
        if (!str) return 0;
        memcpy(str, data, size);
        str[size] = 0;
        css_init();

        /* whole string, as ui_load_css_string() does */
        parser = css_parser_create("fuzz");
        for (cur = str, len = 1; len > 0; cur += len) {
                len = css_parser_parse(parser, cur);
        }
        css_parser_destroy(parser);

        /* 511-byte chunks, as ui_load_css_file() does */
        parser = css_parser_create("fuzz-chunked");
        len = strlen(str);
        for (off = 0; off < len; off += n) {
                n = len - off > 511 ? 511 : len - off;
                memcpy(buff, str + off, n);
                buff[n] = 0;
                css_parser_parse(parser, buff);
        }
        css_parser_destroy(parser);

        /* the first line, as a selector, against the parsed rules */
        nl = strchr(str, '\n');
        if (nl) *nl = 0;
        s = css_selector_create(str);
        if (s) {
                css_select_style(s);
                css_selector_destroy(s);
        }
        css_remove_style_rules("fuzz");
        css_remove_style_rules("fuzz-chunked");
        css_destroy();
        free(str);
        return 0;
}
