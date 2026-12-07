#!/usr/bin/env bash
#
# mayhem/build.sh — build LCUI's sub-libraries, the fuzz harnesses and the upstream ctest suites.
#
# Upstream builds with xmake + xrepo (network). Here the libraries are compiled directly with the
# base image's clang against apt -dev packages (libpng, libjpeg, libyaml, libxml2), so the build is
# air-gapped and re-runnable. The headers xmake would generate from lib/*/src/*.h.in are written by
# this script: the per-library `config.h` files next to their headers (upstream .gitignore covers
# config.h; each lib includes its own "config.h" by that same name), the rest under build/ (ignored).
set -euo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
: "${SRC:=/mayhem}"
: "${STANDALONE_FUZZ_MAIN:=/opt/mayhem/StandaloneFuzzTargetMain.c}"
export SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"
L="$SRC/lib"
OUT="$SRC/build/mayhem"
GEN="$OUT/gen"
mkdir -p "$GEN/router"

# ---- generated headers (what xmake's set_configdir/add_configfiles produce) --------------------
cfg() { # cfg <in> <out> <VERSION> <defines...>
        local in="$1" out="$2" ver="$3"; shift 3
        local maj min alt; IFS=. read -r maj min alt <<<"${ver%%-*}"
        local sed_args=(-e "s/\${VERSION}/$ver/g" -e "s/\${VERSION_MAJOR}/$maj/g"
                        -e "s/\${VERSION_MINOR}/$min/g" -e "s/\${VERSION_ALTER}/$alt/g")
        local d
        for d in "$@"; do sed_args+=(-e "s/\${define $d}/#define $d 1/"); done
        sed_args+=(-e 's/^\${define \([A-Z_0-9]*\)}/\/* #undef \1 *\//')
        sed "${sed_args[@]}" "$in" > "$out.tmp" && mv "$out.tmp" "$out"
}
cfg "$L/yutil/include/yutil/config.h.in" "$L/yutil/include/yutil/config.h" 1.0.0 YUTIL_STATIC_BUILD
cfg "$L/thread/src/thread.h.in"   "$GEN/thread.h"         1.0.0 LIBTHREAD_STATIC_BUILD
cfg "$L/css/src/config.h.in"      "$L/css/include/css/config.h" 1.0.0 LIBCSS_STATIC_BUILD
cfg "$L/pandagl/src/config.h.in"  "$L/pandagl/include/pandagl/config.h" 1.0.0 PANDAGL_STATIC_BUILD \
        PANDAGL_HAS_TEXT PANDAGL_HAS_FONT PANDAGL_HAS_FREETYPE PANDAGL_HAS_IMAGE PANDAGL_HAS_LIBPNG PANDAGL_HAS_LIBJPEG
cfg "$L/ui/src/config.h.in"       "$L/ui/include/ui/config.h" 1.0.0 LIBUI_STATIC_BUILD
cfg "$L/ui-xml/src/config.h.in"   "$L/ui-xml/include/ui_xml/config.h" 1.0.0 LIBUI_XML_STATIC_BUILD LIBUI_XML_HAS_LIBXML2
cfg "$L/router/src/version.h.in"  "$GEN/router/version.h"  1.0.0 LIBROUTER_STATIC_BUILD
cfg "$L/i18n/src/i18n.h.in"       "$GEN/i18n.h"            1.0.0 LIBI18N_STATIC_BUILD LIBI18N_HAS_YAML
# app layer (ptk with X11, ui-server, the root lcui library): only the lcui-tests suite links it
cfg "$L/ptk/src/config.h.in"      "$L/ptk/include/ptk/config.h" 1.0.0 PTK_STATIC_BUILD PTK_HAS_LIBX11
cfg "$L/ui-server/src/config.h.in" "$L/ui-server/include/ui_server/config.h" 1.0.0 LIBUI_SERVER_STATIC_BUILD
cfg "$SRC/src/config.h.in"        "$SRC/include/LCUI/config.h" 3.0.0 LCUI_STATIC_BUILD
sed -i 's/\${GIT_COMMIT}/mayhem/' "$SRC/include/LCUI/config.h"

# lib/ui/src/ui_widget_id.c includes the app-level umbrella <LCUI.h> but uses nothing from it
# (only libthread + libui); the umbrella pulls in ptk/ui-server/app headers that the UI libraries
# do not depend on. Give the libraries a stand-in that includes what they use.
# (The stand-in lives in its own directory, on libui's include path only, so the app layer and
# lcui-tests below see the real include/LCUI.h.)
mkdir -p "$OUT/stub"
printf '#include <yutil.h>\n#include <thread.h>\n#include <ui.h>\n' > "$OUT/stub/LCUI.h"
rm -f "$GEN/LCUI.h"

INCS=(-I"$GEN" -I"$GEN/router" -I"$L/yutil/include" -I"$L/thread/include" -I"$L/css/include"
      -I"$L/pandagl/include" -I"$L/ui/include" -I"$L/ui-xml/include" -I"$L/router/include"
      -I"$L/i18n/include" -I"$L/ctest/include" $(pkg-config --cflags libxml-2.0 libpng yaml-0.1 freetype2))
DEFS=(-std=gnu11 -D_GNU_SOURCE=1 -DUNICODE -D_UNICODE -DYUTIL_EXPORTS)
SYSLIBS=($(pkg-config --libs libxml-2.0 libpng yaml-0.1 freetype2) -ljpeg -lm -lpthread)

# srcs <lib>: the library's sources as xmake.lua lists them
srcs() {
        case "$1" in
        yutil|thread|router|i18n|ctest) ls "$L/$1"/src/*.c | grep -v win32 ;;
        css|ui|ui-xml) find "$L/$1/src" -name '*.c' | sort ;;
        pandagl) ls "$L"/pandagl/src/*.c "$L"/pandagl/src/font/*.c "$L"/pandagl/src/text/*.c "$L"/pandagl/src/image/*.c ;;
        ptk) ls "$L"/ptk/src/*.c "$L"/ptk/src/linux/*.c ;;
        ui-server) find "$L/ui-server/src" -name '*.c' | sort ;;
        lcui) find "$SRC/src" -name '*.c' | sort ;;
        esac
}

# build_lib <variant-dir> <lib> <cflags...>: one static archive
build_lib() {
        local dir="$1" lib="$2"; shift 2
        local stub=(); [ "$lib" = ui ] && stub=(-I"$OUT/stub")
        rm -rf "$dir/obj/$lib"; mkdir -p "$dir/obj/$lib"
        srcs "$lib" | xargs -P"$MAYHEM_JOBS" -I{} sh -c \
                'f="$1"; shift; o="$0/$(printf %s "${f%.c}" | sed "s,/,_,g").o"; x=; case "$f" in */yutil/src/dict.c) x=-fno-sanitize=signed-integer-overflow ;; esac; exec "$CC" "$@" $x -c "$f" -o "$o"' \
                "$dir/obj/$lib" {} "${DEFS[@]}" "${stub[@]}" "${INCS[@]}" -I"$L/$lib/src" "$@"
        rm -f "$dir/lib$lib.a"
        ar rcs "$dir/lib$lib.a" "$dir/obj/$lib"/*.o
}
# build_libs <variant-dir> <cflags...>: the sub-libraries the fuzz targets use
build_libs() {
        local dir="$1"; shift
        local lib
        for lib in yutil thread css pandagl ui ui-xml router i18n ctest; do
                build_lib "$dir" "$lib" "$@"
        done
}
LIBORDER=(libui-xml.a libui.a libcss.a libpandagl.a librouter.a libi18n.a libthread.a libyutil.a)

# UBSan relaxations (ASan and every other UBSan check stay on and halting):
#  - shift:    css/style_value.h packs a 255 alpha with `a << 24` into int during css_init()
#              (fires on every input before any input is read);
#  - function: every container destroy callback is a `void (*)(void *)` called with a typed
#              function (list_destroy(&l, css_valdef_destroy), ...), the C idiom throughout LCUI;
#  - alignment: the BMP reader reads packed header fields through uint32_t pointers (bmp.c:52);
#  - pointer-overflow: `NULL + 0` on empty glyph bitmaps (font/bitmap.c:42);
#  - signed-integer-overflow on yutil/src/dict.c only: dict_fingerprint() is a hash that wraps
#    on purpose (dict.c:601).
# ---- 1) sanitized, instrumented libraries ------------------------------------------------------
FUZZ_CFLAGS=(-O1 $SANITIZER_FLAGS $DEBUG_FLAGS -fsanitize=fuzzer-no-link -fno-sanitize=shift,function,alignment,pointer-overflow)
build_libs "$OUT/fuzz" "${FUZZ_CFLAGS[@]}"

# lsan_off: leaks are not the bug class we fuzz for (SPEC §6.2 item 15)
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c "$SRC/mayhem/lsan_off.cc" -o "$OUT/lsan_off.o"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$OUT/standalone_main.o"

# ---- 2) harnesses: fuzzer + standalone reproducer ----------------------------------------------
FUZZERS=(css_parser image_reader router_location i18n_yaml text_style_tag ui_xml ui_css ui_image)
for f in "${FUZZERS[@]}"; do
        h="$SRC/mayhem/harnesses/fuzz_$f.c"
        libs=()
        for a in "${LIBORDER[@]}"; do libs+=("$OUT/fuzz/$a"); done
        $CC "${DEFS[@]}" "${INCS[@]}" $SANITIZER_FLAGS $DEBUG_FLAGS -fno-sanitize=shift,function,alignment,pointer-overflow -O1 \
                $LIB_FUZZING_ENGINE "$h" "$OUT/lsan_off.o" "${libs[@]}" "${SYSLIBS[@]}" \
                -o "$SRC/fuzz_$f"
        $CC "${DEFS[@]}" "${INCS[@]}" $SANITIZER_FLAGS $DEBUG_FLAGS -fno-sanitize=shift,function,alignment,pointer-overflow -O1 \
                "$h" "$OUT/standalone_main.o" "$OUT/lsan_off.o" "${libs[@]}" "${SYSLIBS[@]}" \
                -o "$SRC/fuzz_$f-standalone"
done

# ---- 3) upstream ctest suites, NORMAL flags ----------------------------------------------------
build_libs "$OUT/test" -O1 -g $COVERAGE_FLAGS
T="$OUT/test"
mkdir -p "$OUT/tests"
tbuild() { # tbuild <name> <sources...>
        local name="$1"; shift
        $CC "${DEFS[@]}" "${INCS[@]}" -O1 -g $COVERAGE_FLAGS "$@" \
                "$T/libctest.a" "$T/libui-xml.a" "$T/libui.a" "$T/libcss.a" "$T/libpandagl.a" \
                "$T/librouter.a" "$T/libi18n.a" "$T/libthread.a" "$T/libyutil.a" "${SYSLIBS[@]}" \
                -o "$OUT/tests/$name"
}

tbuild css-tests "$L"/css/tests/*.c -I"$L/css/tests"
tbuild router-tests "$L/router/tests/test.c"
tbuild i18n-tests "$L/i18n/tests/test.c"
tbuild pandagl-tests "$L"/pandagl/tests/*.c
tbuild thread-tests "$L/thread/tests/main.c" "$L/thread/tests/test_thread.c"
tbuild ui-tests "$L/ui/tests/main.c" "$L/ui/tests/test_image_target.c" "$L/ui/tests/test_image_cache.c" \
        "$L/ui/tests/test_image_loader.c" -I"$L/ui/src"
tbuild ui-xml-tests "$L"/ui-xml/tests/*.c
tbuild ctest-tests "$L"/ctest/tests/main.c "$L"/ctest/tests/test_str.c "$L"/ctest/tests/test_grep.c

# app layer for libptk-tests and lcui-tests: ptk (X11 backend), ui-server and src/ (the root lcui
# library). The real include/LCUI.h comes before the stand-in under $GEN.
APP_INCS=(-I"$SRC/include" -I"$L/ptk/include" -I"$L/ui-server/include")
for lib in ptk ui-server lcui; do
        build_lib "$T" "$lib" "${APP_INCS[@]}" -O1 -g $COVERAGE_FLAGS
done
APP_LIBS=("$T/liblcui.a" "$T/libui-server.a" "$T/libptk.a" -lX11 -ldl)
tbuild libptk-tests "${APP_INCS[@]}" -I"$L/ptk/src" "$L"/ptk/tests/main.c "$L"/ptk/tests/test_steptimer.c \
        "$L"/ptk/tests/test_timer_scheduler.c "${APP_LIBS[@]}"
tbuild lcui-tests "${APP_INCS[@]}" -I"$SRC/tests/helpers" -I"$L/ui/src" "$SRC"/tests/main.c \
        "$SRC"/tests/integration/*.c "$SRC"/tests/scenes/*.c "${APP_LIBS[@]}"
echo "build.sh: done"
