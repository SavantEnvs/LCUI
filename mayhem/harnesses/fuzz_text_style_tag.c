/* Fuzz LCUI's text engine (lib/pandagl/text): UTF-8 input with [color=..][b][size=..] style tags
 * is decoded, written with style tags enabled, typeset and rendered (built-in font). The first
 * byte picks layout options (multiline / autowrap / word-break / fixed width). */
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>
#include <pandagl.h>
#include <yutil.h>

int LLVMFuzzerInitialize(int *argc, char ***argv)
{
        (void)argc; (void)argv;
        logger_set_level(LOGGER_LEVEL_OFF);
        return 0;
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
        uint8_t opt;
        char *str;
        wchar_t *wstr;
        size_t n;
        pd_text_t *text;
        pd_canvas_t canvas;
        pd_rect_t area;
        list_t rects;

        if (size < 1 || size > 8192) return -1; /* bound typesetting work per input */
        /* Fresh font library per input: its glyph-bitmap cache (keyed on font, glyph and the
         * input-controlled [size=N]) must not carry over between inputs. */
        pd_font_library_init();
        opt = data[0];
        str = malloc(size);
        wstr = malloc(sizeof(wchar_t) * (size + 1));
        memcpy(str, data + 1, size - 1);
        str[size - 1] = 0;
        n = decode_utf8(wstr, str, size);
        wstr[n < size ? n : size] = 0;

        text = pd_text_create();
        pd_text_set_style_tag(text, true);
        pd_text_set_multiline(text, opt & 1);
        pd_text_set_autowrap(text, (opt >> 1) & 1);
        pd_text_set_word_break(text, (opt >> 2) & 1 ? PD_WORD_BREAK_BREAK_ALL : PD_WORD_BREAK_NORMAL);
        if (opt & 8) pd_text_set_fixed_size(text, 120, 80);
        else pd_text_set_max_size(text, 240, 160);
        pd_text_write(text, wstr, NULL);
        list_create(&rects);
        pd_text_update(text, &rects);
        list_destroy(&rects, free);
        pd_canvas_init(&canvas);
        canvas.color_type = PD_COLOR_TYPE_ARGB;
        if (pd_canvas_create(&canvas, 128, 96) == 0) {
                area.x = 0; area.y = 0; area.width = 128; area.height = 96;
                pd_text_render_to(text, area, (pd_pos_t){ 0, 0 }, &canvas);
        }
        pd_canvas_destroy(&canvas);
        pd_text_destroy(text);
        pd_font_library_destroy();
        free(wstr);
        free(str);
        return 0;
}
