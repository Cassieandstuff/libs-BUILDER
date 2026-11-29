# A generated asset made through builder_asset and staged into a mod (driven by RunSelfTest.cmake, which builds two copies
# of this tree against one cache).
cmake_minimum_required(VERSION 3.25)
project(BuilderAssetTest LANGUAGES C)

include(FetchContent)
FetchContent_Declare(BUILDER SOURCE_DIR "${BUILDER_ROOT}")
FetchContent_MakeAvailable(BUILDER)

# gen.h reaches the generator only through its precompiled header, and the two u.c share a file name: both are paths the
# compiler reports differently from a plain #include.
add_executable(demo-gen src/gen.c src/a/u.c src/b/u.c)
target_precompile_headers(demo-gen PRIVATE src/pch.h)

set(ASSET_DATA "${CMAKE_CURRENT_SOURCE_DIR}/data" CACHE PATH "the generator's input folder")
builder_asset(demo-asset
    GENERATOR demo-gen
    COMMAND "$<TARGET_FILE:demo-gen>" "${ASSET_DATA}/in.txt" "@ENTRY@" "${RUN_LOG}"
    INPUTS  "${ASSET_DATA}"
    OUTPUTS out/Demo.hky TO gen/plugins/Demo.hky
    HISTORY "${CMAKE_BINARY_DIR}/history")

builder_stage_generated(MOD "Asset Mod" DIR gen DEPENDS builder-asset-demo-asset)
