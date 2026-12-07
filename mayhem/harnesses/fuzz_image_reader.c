/* Fuzz LCUI's image readers (lib/pandagl: BMP, PNG via libpng, JPEG via libjpeg) through the
 * public in-memory reader: probe -> read_header -> read_data, as pd_read_image_from_file() does
 * (read_data installs the decoders' own setjmp error handler). */
#include <stdint.h>
#include <stdlib.h>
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
        pd_canvas_t img;
        pd_image_reader_t *reader;

        reader = pd_image_reader_create_from_memory(data, size);
        if (!reader) return 0;
        /* keep decoded images bounded so the fuzzer explores the decoders, not malloc */
        pd_image_reader_set_max_pixels(reader, 4096 * 4096);
        pd_canvas_init(&img);
        if (pd_image_reader_read_header(reader) == PD_OK) {
                pd_image_reader_read_data(reader, &img);
        }
        pd_canvas_destroy(&img);
        pd_image_reader_destroy(reader);
        return 0;
}
