/* Fuzz LCUI's style computation + layout (lib/ui over lib/css): the input up to the first NUL
 * is a stylesheet loaded with ui_load_css_string(); the rest is an inline "property:value" declaration set on a
 * child of a small fixed widget tree; then ui_update() computes styles and lays the tree out.
 * The UI library is initialized and destroyed per input. */
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <ui.h>
#include <yutil.h>

int LLVMFuzzerInitialize(int *argc, char ***argv)
{
        (void)argc; (void)argv;
        logger_set_level(LOGGER_LEVEL_OFF);
        return 0;
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
        char *buf, *inline_style;
        ui_widget_t *parent, *a, *b, *c;

        buf = malloc(size + 2);
        if (!buf) return 0;
        memcpy(buf, data, size);
        buf[size] = 0;
        buf[size + 1] = 0;
        inline_style = buf + strlen(buf) + 1;

        ui_init();
        parent = ui_create_widget(NULL);
        ui_widget_set_id(parent, "root");
        ui_widget_add_class(parent, "box");
        a = ui_create_widget(NULL);
        ui_widget_set_id(a, "a");
        ui_widget_add_class(a, "item");
        ui_widget_add_class(a, "first");
        b = ui_create_widget("text");
        ui_widget_set_id(b, "b");
        ui_widget_add_class(b, "item");
        c = ui_create_widget(NULL);
        ui_widget_set_id(c, "c");
        ui_widget_add_class(c, "item");
        ui_widget_append(parent, a);
        ui_widget_append(parent, b);
        ui_widget_append(a, c);
        ui_root_append(parent);

        ui_load_css_string(buf, "fuzz");
        if (inline_style < buf + size + 1) {
                /* "property:value", as an inline style declaration */
                char *colon = strchr(inline_style, ':');
                if (colon) {
                        *colon = 0;
                        ui_widget_set_style_string(b, inline_style, colon + 1);
                }
        }
        ui_update();
        ui_unload_css_string("fuzz");
        ui_update();
        ui_destroy();
        free(buf);
        return 0;
}
