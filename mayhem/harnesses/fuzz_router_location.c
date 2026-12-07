/* Fuzz LCUI's router (lib/router): input lines 1..n-1 are route patterns ("/a/:id"), the last
 * line is a location ("/path?query#hash") that is parsed, matched, resolved and stringified. */
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <router.h>
#include <yutil.h>

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
        char *str, *line, *next, *s;
        router_t *router;
        router_config_t *config;
        router_location_t *loc, *raw;
        router_route_t *route;
        router_resolved_t *resolved;

        str = malloc(size + 1);
        if (!str) return 0;
        memcpy(str, data, size);
        str[size] = 0;
        router = router_create("fuzz");
        line = str;
        while ((next = strchr(line, '\n'))) {
                *next = 0;
                config = router_config_create();
                router_config_set_path(config, line);
                router_config_set_name(config, line);
                router_add_route_record(router, config, NULL);
                router_config_destroy(config);
                line = next + 1;
        }
        raw = router_location_create(NULL, line);
        loc = router_location_normalize(raw, NULL, false);
        s = router_location_stringify(loc);
        free(s);
        route = router_match(router, raw, NULL);
        if (route) {
                router_route_destroy(route);
        }
        resolved = router_resolve(router, raw, false);
        if (resolved) {
                s = router_location_stringify(router_resolved_get_location(resolved));
                free(s);
                router_resolved_destroy(resolved);
        }
        router_push(router, raw);
        router_location_destroy(loc);
        router_location_destroy(raw);
        router_destroy(router);
        free(str);
        return 0;
}
