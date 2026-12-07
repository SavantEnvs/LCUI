/* Fuzz LCUI's i18n YAML dictionary loader (lib/i18n, libyaml token walk). The loader only takes
 * a file path (i18n_load_language), so the input is written to a scratch file under $TMPDIR. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <i18n.h>
#include <yutil.h>

static char path[4096];

int LLVMFuzzerInitialize(int *argc, char ***argv)
{
        const char *tmp = getenv("TMPDIR");
        int fd;

        (void)argc; (void)argv;
        logger_set_level(LOGGER_LEVEL_OFF);
        snprintf(path, sizeof(path), "%s/lcui-i18n-XXXXXX", tmp && *tmp ? tmp : "/tmp");
        fd = mkstemp(path);
        if (fd < 0) abort();
        close(fd);
        return 0;
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
        FILE *fp = fopen(path, "wb");

        if (!fp) abort();
        fwrite(data, 1, size, fp);
        fclose(fp);
        if (i18n_load_language(L"fuzz", path)) {
                i18n_change_language(L"fuzz");
                i18n_translate(L"name");
                i18n_translate(L"button.ok");
                i18n_translate(L"a.b.c");
        }
        i18n_clear();
        return 0;
}
