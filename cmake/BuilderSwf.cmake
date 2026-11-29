# BuilderSwf.cmake — Scaleform movies (.swf) compiled at build time from readable source by JPEXS FFDec.
#
# Source of record is a folder: base.xml (FFDec's SWF XML: stage, symbols, ExportAssets, placeholder action tags),
# optional scripts/ (AS2, laid out as FFDec exports them: frame_1/DoAction.as, <export name>.as for a symbol's
# DoInitAction, __Packages/<pkg>/<Class>.as) and optional images/*.png (embedded as linkage bitmaps named by file).
# The .swf is a build artifact: never committed. Ported from Skyrim Content Tools' sct_build_swf, minus bash.
include_guard(GLOBAL)

# Finds java and ffdec.jar once per build tree. A given jar (cache or environment BUILDER_FFDEC_JAR) is used as is;
# otherwise the pinned release is fetched into BUILDER_TOOLS_CACHE (environment), else the build tree, and its jar is
# checked against the pin. Every miss is fatal: a missing compiler never ships a stale menu.
function(_builder_swf_tools)
    get_property(done GLOBAL PROPERTY BUILDER_SWF_TOOLS)
    if(done)
        return()
    endif()

    # The FFDec fetched when none is given: the release and the SHA256 of its ffdec.jar. Set here, not at file
    # scope: include_guard(GLOBAL) runs the file once, in whichever directory includes it first, and a consumer
    # calling from any other directory would see neither variable.
    set(_BUILDER_FFDEC_VERSION "26.3.0")
    set(_BUILDER_FFDEC_JAR_SHA256 "1587e60b2ec2c0e4f5721fd5f2aaaf2379f6d416569de99054b5c5d1e9ba841c")

    set(java_hints "")
    if(DEFINED ENV{JAVA_HOME})
        list(APPEND java_hints "$ENV{JAVA_HOME}/bin")
    endif()
    find_program(BUILDER_JAVA java HINTS ${java_hints} PATHS "C:/Program Files/Common Files/Oracle/Java/javapath")
    if(NOT BUILDER_JAVA)
        message(FATAL_ERROR "builder: compiling a .swf needs java (JRE 11+): install one, or set BUILDER_JAVA")
    endif()

    if(NOT BUILDER_FFDEC_JAR AND DEFINED ENV{BUILDER_FFDEC_JAR})
        file(TO_CMAKE_PATH "$ENV{BUILDER_FFDEC_JAR}" given)
        set(BUILDER_FFDEC_JAR "${given}" CACHE FILEPATH "JPEXS FFDec's ffdec.jar, used to compile .swf movies" FORCE)
    endif()
    if(BUILDER_FFDEC_JAR)
        if(NOT EXISTS "${BUILDER_FFDEC_JAR}")
            message(FATAL_ERROR "builder: BUILDER_FFDEC_JAR is '${BUILDER_FFDEC_JAR}', which does not exist")
        endif()
    else()
        if(DEFINED ENV{BUILDER_TOOLS_CACHE})
            file(TO_CMAKE_PATH "$ENV{BUILDER_TOOLS_CACHE}" cache)
        else()
            set(cache "${CMAKE_BINARY_DIR}/_builder-tools")
        endif()
        set(home "${cache}/ffdec-${_BUILDER_FFDEC_VERSION}")
        set(jar "${home}/ffdec.jar")
        if(NOT EXISTS "${jar}")
            set(url "https://github.com/jindrapetrik/jpexs-decompiler/releases/download/version${_BUILDER_FFDEC_VERSION}/ffdec_${_BUILDER_FFDEC_VERSION}.zip")
            message(STATUS "BUILDER: fetching FFDec ${_BUILDER_FFDEC_VERSION} into ${home}")
            file(DOWNLOAD "${url}" "${home}.zip" STATUS st TLS_VERIFY ON)
            list(GET st 0 rc)
            if(NOT rc EQUAL 0)
                list(GET st 1 why)
                file(REMOVE "${home}.zip")
                message(FATAL_ERROR "builder: fetching FFDec from ${url} failed (${why}); set BUILDER_FFDEC_JAR to a "
                                    "local ffdec.jar instead")
            endif()
            file(ARCHIVE_EXTRACT INPUT "${home}.zip" DESTINATION "${home}")
            file(REMOVE "${home}.zip")
        endif()
        file(SHA256 "${jar}" sum)
        if(NOT sum STREQUAL _BUILDER_FFDEC_JAR_SHA256)
            message(FATAL_ERROR "builder: ${jar} is not FFDec ${_BUILDER_FFDEC_VERSION} (SHA256 ${sum}); delete "
                                "${home} to fetch it again")
        endif()
        set(BUILDER_FFDEC_JAR "${jar}" CACHE FILEPATH "JPEXS FFDec's ffdec.jar, used to compile .swf movies" FORCE)
    endif()
    message(STATUS "BUILDER: .swf movies compile with ${BUILDER_FFDEC_JAR}")
    set_property(GLOBAL PROPERTY BUILDER_SWF_TOOLS TRUE)
endfunction()

# builder_swf(<target> SRC <source dir> OUT <file.swf>)
function(builder_swf target)
    cmake_parse_arguments(PARSE_ARGV 1 A "" "SRC;OUT" "")
    if(NOT A_SRC OR NOT A_OUT)
        message(FATAL_ERROR "builder_swf: SRC and OUT are required")
    endif()
    cmake_path(ABSOLUTE_PATH A_SRC BASE_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}" NORMALIZE)
    cmake_path(ABSOLUTE_PATH A_OUT BASE_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}" NORMALIZE)
    if(NOT EXISTS "${A_SRC}/base.xml")
        message(FATAL_ERROR "builder_swf: no base.xml in ${A_SRC}")
    endif()
    _builder_swf_tools()

    file(GLOB_RECURSE srcs CONFIGURE_DEPENDS "${A_SRC}/base.xml" "${A_SRC}/scripts/*" "${A_SRC}/images/*")
    string(MAKE_C_IDENTIFIER "${target}" id)
    add_custom_command(OUTPUT "${A_OUT}"
        COMMAND "${CMAKE_COMMAND}" "-DJAVA=${BUILDER_JAVA}" "-DJAR=${BUILDER_FFDEC_JAR}" "-DSRC=${A_SRC}"
                "-DOUT=${A_OUT}" "-DTMP=${CMAKE_CURRENT_BINARY_DIR}/_builder-swf/${id}"
                -P "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/BuilderSwfRun.cmake"
        DEPENDS ${srcs} "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/BuilderSwfRun.cmake"
        COMMENT "BUILDER: compiling ${A_OUT}"
        VERBATIM)
    add_custom_target(${target} DEPENDS "${A_OUT}")
    set_target_properties(${target} PROPERTIES FOLDER "BUILDER")
endfunction()

# builder_stage_swf(MOD|APP "<Name>" SRC <source dir> TO <path in the product, e.g. Interface/My/Menu.swf>)
function(builder_stage_swf)
    cmake_parse_arguments(PARSE_ARGV 0 A "" "MOD;APP;SRC;TO" "")
    if(NOT A_TO MATCHES "\\.swf$")
        message(FATAL_ERROR "builder_stage_swf: TO names the .swf inside the product (got '${A_TO}')")
    endif()
    if(A_MOD AND NOT A_APP)
        set(kind MOD)
        set(name "${A_MOD}")
    elseif(A_APP AND NOT A_MOD)
        set(kind APP)
        set(name "${A_APP}")
    else()
        message(FATAL_ERROR "builder_stage_swf: give exactly one of MOD or APP")
    endif()
    string(MAKE_C_IDENTIFIER "swf_${name}_${A_TO}" target)
    set(root "${CMAKE_CURRENT_BINARY_DIR}/_builder-swf-stage/${target}")
    builder_swf(${target} SRC "${A_SRC}" OUT "${root}/${A_TO}")
    builder_stage_generated(${kind} "${name}" DIR "${root}" DEPENDS ${target})
endfunction()
