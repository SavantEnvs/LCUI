/* Fuzz LCUI's UI image loader (lib/ui: ui_image.c / ui_image_loader.c / ui_image_cache.c over the
 * pandagl BMP/PNG/JPEG readers): the input is written to a scratch file under $TMPDIR, requested
 * both at natural size and as a 64x64 thumbnail, loaded (ui_load_images) and its events
 * processed, as the UI does for background-image/<img> sources. The UI library and the image
 * cache are reset per input. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <ui.h>
#include <yutil.h>

static char path[4096];

int LLVMFuzzerInitialize(int *argc, char ***argv)
{
        const char *tmp = getenv("TMPDIR");
        int fd;

        (void)argc; (void)argv;
        logger_set_level(LOGGER_LEVEL_OFF);
        snprintf(path, sizeof(path), "%s/lcui-img-XXXXXX", tmp && *tmp ? tmp : "/tmp");
        fd = mkstemp(path);
        if (fd < 0) abort();
        close(fd);
        return 0;
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
        ui_image_request_t thumb = { 64, 64, UI_IMAGE_FIT_CONTAIN, false };
        ui_image_t *full, *small;
        FILE *fp = fopen(path, "wb");

        if (!fp) abort();
        fwrite(data, 1, size, fp);
        fclose(fp);
        ui_init();
        full = ui_image_create(path);
        small = ui_image_request(path, &thumb);
        ui_load_images();
        ui_process_image_events();
        ui_load_images();
        ui_process_image_events();
        if (small) ui_image_destroy(small);
        if (full) ui_image_destroy(full);
        ui_clear_images();
        ui_destroy();
        return 0;
}
