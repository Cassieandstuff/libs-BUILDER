# BuilderSwfRun.cmake — one .swf from its source folder (run by builder_swf with -P; see BuilderSwf.cmake).
#
#   -DJAVA=<java> -DJAR=<ffdec.jar> -DSRC=<source dir> -DOUT=<file.swf> -DTMP=<scratch dir>
#
# 1) images/*.png get a placeholder bitmap + ExportAssets in front of base.xml's last ShowFrame, 2) FFDec turns the
# XML into a SWF, 3) each placeholder is replaced by its PNG, 4) scripts/ is compiled over the placeholder actions.
cmake_minimum_required(VERSION 3.25)

foreach(v JAVA JAR SRC OUT TMP)
    if(NOT ${v})
        message(FATAL_ERROR "BuilderSwfRun: -D${v}= is required")
    endif()
endforeach()

file(REMOVE_RECURSE "${TMP}")
file(MAKE_DIRECTORY "${TMP}")

# FFDec reports some failures only on its output, with a zero exit: a step counts only if its file appears.
function(ffdec out)
    file(REMOVE "${out}")
    execute_process(COMMAND "${JAVA}" -jar "${JAR}" ${ARGN} "${out}"
        RESULT_VARIABLE rc OUTPUT_VARIABLE log ERROR_VARIABLE log)
    if(NOT rc EQUAL 0 OR NOT EXISTS "${out}")
        message(FATAL_ERROR "BuilderSwfRun: FFDec ${ARGV1} failed (${rc}) for ${SRC}:\n${log}")
    endif()
endfunction()
function(ffdec_import in out scripts)
    file(REMOVE "${out}")
    execute_process(COMMAND "${JAVA}" -jar "${JAR}" -importScript "${in}" "${out}" "${scripts}"
        RESULT_VARIABLE rc OUTPUT_VARIABLE log ERROR_VARIABLE log)
    if(NOT rc EQUAL 0 OR NOT EXISTS "${out}" OR log MATCHES "(SEVERE|Exception|rror)")
        message(FATAL_ERROR "BuilderSwfRun: FFDec -importScript failed (${rc}) for ${SRC}:\n${log}")
    endif()
endfunction()

file(READ "${SRC}/base.xml" xml)

# The zlib of one transparent ARGB pixel: the DefineBitsLossless2 payload FFDec -replace overwrites with the PNG.
set(placeholder "789c63606060000000040001")
file(GLOB pngs LIST_DIRECTORIES false "${SRC}/images/*.png")
list(SORT pngs)
set(images "")
if(pngs)
    set(tags "")
    set(ids "")
    set(names "")
    set(cid 100)
    foreach(png IN LISTS pngs)
        cmake_path(GET png FILENAME fname)
        string(APPEND tags "<item type=\"DefineBitsLossless2Tag\" bitmapFormat=\"5\" bitmapHeight=\"1\" bitmapWidth=\"1\" "
                           "characterID=\"${cid}\" forceWriteAsLong=\"true\" zlibBitmapData=\"${placeholder}\"/>")
        string(APPEND ids "<item>${cid}</item>")
        string(APPEND names "<item>${fname}</item>")
        list(APPEND images "${cid}" "${png}")
        math(EXPR cid "${cid} + 1")
    endforeach()
    # The LAST ShowFrame: a symbol's own frames (inside its subTags) come before the movie's, so the first one may
    # not be the movie's.
    string(FIND "${xml}" "<item type=\"ShowFrameTag\"" at REVERSE)
    if(at EQUAL -1)
        message(FATAL_ERROR "BuilderSwfRun: ${SRC}/base.xml has no ShowFrameTag to put the images before")
    endif()
    string(SUBSTRING "${xml}" 0 ${at} head)
    string(SUBSTRING "${xml}" ${at} -1 tail)
    set(xml "${head}${tags}<item type=\"ExportAssetsTag\" forceWriteAsLong=\"true\"><tags>${ids}</tags><names>${names}</names></item>${tail}")
endif()
file(WRITE "${TMP}/base.xml" "${xml}")

ffdec("${TMP}/base.swf" -xml2swf "${TMP}/base.xml")
set(cur "${TMP}/base.swf")

# One image per -replace call: FFDec's multi-pair form mis-parses id/file lists.
set(n 0)
while(images)
    list(POP_FRONT images cid png)
    set(next "${TMP}/img_${n}.swf")
    file(REMOVE "${next}")
    execute_process(COMMAND "${JAVA}" -jar "${JAR}" -replace "${cur}" "${next}" "${cid}" "${png}"
        RESULT_VARIABLE rc OUTPUT_VARIABLE log ERROR_VARIABLE log)
    if(NOT rc EQUAL 0 OR NOT EXISTS "${next}")
        message(FATAL_ERROR "BuilderSwfRun: FFDec -replace ${png} failed (${rc}):\n${log}")
    endif()
    set(cur "${next}")
    math(EXPR n "${n} + 1")
endwhile()

cmake_path(GET OUT PARENT_PATH outdir)
file(MAKE_DIRECTORY "${outdir}")
if(IS_DIRECTORY "${SRC}/scripts")
    ffdec_import("${cur}" "${TMP}/out.swf" "${SRC}/scripts")
    set(cur "${TMP}/out.swf")
endif()
file(COPY_FILE "${cur}" "${OUT}")
file(SIZE "${OUT}" bytes)
message(STATUS "BUILDER: built ${OUT} (${bytes} bytes)")
