/* Fuzz LCUI's XML UI builder (lib/ui-xml over libxml2) through ui_load_xml_file(), the entry
 * applications use to load their UI documents: the input is written to a scratch file under
 * $TMPDIR, the built widget tree is attached to the root and laid out (ui_update), then torn
 * down. The UI library is initialized and destroyed per input so no widget/CSS state carries
 * between inputs.
 * (ui_load_xml_string() is not used: it dereferences a NULL xmlGetLastError() on a 0-byte
 * input, ui_xml.c:77, so every run would stop at the empty input.) */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <ui.h>
#include <ui_xml.h>
#include <yutil.h>

static char path[4096];

int LLVMFuzzerInitialize(int *argc, char ***argv)
{
        const char *tmp = getenv("TMPDIR");
        int fd;

        (void)argc; (void)argv;
        logger_set_level(LOGGER_LEVEL_OFF);
        snprintf(path, sizeof(path), "%s/lcui-ui-XXXXXX", tmp && *tmp ? tmp : "/tmp");
        fd = mkstemp(path);
        if (fd < 0) abort();
        close(fd);
        return 0;
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
        ui_widget_t *w;
        FILE *fp = fopen(path, "wb");

        if (!fp) abort();
        fwrite(data, 1, size, fp);
        fclose(fp);
        ui_init();
        w = ui_load_xml_file(path);
        if (w) {
                ui_root_append(w);
                ui_update();
        }
        ui_destroy();
        return 0;
}
