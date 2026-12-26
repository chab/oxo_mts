cmake_minimum_required(VERSION 3.25)

set(OXO_MARKETING_VERSION "1.0.0")
set(OXO_BUILD_NUMBER "1")

if(NOT CMAKE_HOST_SYSTEM_NAME STREQUAL "Darwin")
    project(OxoMtsVST3
        VERSION ${OXO_MARKETING_VERSION}
        DESCRIPTION "Oxo MTS — MTS-ESP Master VST3 plugin with 12-note table and 8 quantized scenes"
        LANGUAGES C CXX
    )
else()
    set(CMAKE_OSX_DEPLOYMENT_TARGET 14.0 CACHE STRING "macOS deployment target" FORCE)
    set(CMAKE_OSX_ARCHITECTURES "arm64;x86_64" CACHE STRING "build architectures")

    project(OxoMtsVST3
        VERSION ${OXO_MARKETING_VERSION}
        DESCRIPTION "Oxo MTS — MTS-ESP Master VST3 plugin with 12-note table and 8 quantized scenes"
        LANGUAGES C CXX OBJC OBJCXX Swift
    )
endif()

set(vst3sdk_SOURCE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../third_party/vst3sdk")
if(NOT EXISTS "${vst3sdk_SOURCE_DIR}/CMakeLists.txt")
    message(FATAL_ERROR
        "VST3 SDK not found. Clone it with:\n"
        "git clone --depth 1 --branch v3.7.12_build_20 --recurse-submodules --shallow-submodules "
        "https://github.com/steinbergmedia/vst3sdk.git third_party/vst3sdk")
endif()

set(SMTG_ENABLE_VSTGUI_SUPPORT OFF CACHE BOOL "" FORCE)
set(SMTG_ENABLE_VST3_PLUGIN_EXAMPLES OFF CACHE BOOL "" FORCE)
set(SMTG_ENABLE_VST3_HOSTING_EXAMPLES OFF CACHE BOOL "" FORCE)
set(SMTG_ENABLE_AUV2_BUILDS OFF CACHE BOOL "" FORCE)

add_subdirectory(${vst3sdk_SOURCE_DIR} ${PROJECT_BINARY_DIR}/vst3sdk)
smtg_enable_vst3_sdk()

# Scope SDK compile options to C-family languages so they do not leak into swiftc.
get_directory_property(OXO_SDK_COMPILE_OPTIONS COMPILE_OPTIONS)
set_directory_properties(PROPERTIES COMPILE_OPTIONS "")
list(REMOVE_ITEM OXO_SDK_COMPILE_OPTIONS -ffast-math -ffp-contract=fast /fp:fast)
foreach(OXO_OPT IN LISTS OXO_SDK_COMPILE_OPTIONS)
    add_compile_options("$<$<COMPILE_LANGUAGE:C,CXX,OBJC,OBJCXX>:${OXO_OPT}>")
endforeach()

set(OXO_CORE_HEADERS
    ../MtsCore/MtsModel.hpp
    ../MtsCore/MtsSolver.hpp
    ../MtsCore/MtsQuantizer.hpp
    ../MtsCore/MtsDocument.hpp
    ../MtsCore/MtsScalaCodec.hpp
    ../MtsCore/MtsMasterBridge.hpp
)

set(OXO_MTS_SOURCES
    ../third_party/mts_esp/libMTSMaster.h
    ../third_party/mts_esp/libMTSMaster.cpp
    source/OxoMtsCIDs.h
    source/OxoMtsParamIDs.h
    source/OxoMtsVst3Engine.h
    source/OxoMtsProcessor.h
    source/OxoMtsProcessor.mm
    source/OxoMtsController.h
    source/OxoMtsController.mm
    source/OxoMtsEntry.cpp
    source/editor/OxoMtsVst3Bridge.h
    ${OXO_CORE_HEADERS}
)

if(SMTG_MAC)
    list(APPEND OXO_MTS_SOURCES
        source/OxoMtsEditorView.h
        source/OxoMtsEditorView.mm
    )
endif()

smtg_add_vst3plugin(OxoMtsVST3
    PACKAGE_NAME OxoMts
    SOURCES_LIST ${OXO_MTS_SOURCES}
)

if(NOT SMTG_MAC)
    set_source_files_properties(
        source/OxoMtsProcessor.mm
        source/OxoMtsController.mm
        PROPERTIES LANGUAGE CXX
    )
    if(NOT MSVC)
        set_source_files_properties(
            source/OxoMtsProcessor.mm
            source/OxoMtsController.mm
            PROPERTIES COMPILE_OPTIONS "-x;c++"
        )
    endif()
endif()

if(SMTG_MAC)
    file(GLOB OXO_SHARED_SWIFT_SOURCES CONFIGURE_DEPENDS
        "${CMAKE_CURRENT_SOURCE_DIR}/../Shared/*.swift")
    add_library(OxoMtsEditor STATIC
        ${OXO_SHARED_SWIFT_SOURCES}
        "${CMAKE_CURRENT_SOURCE_DIR}/source/editor/OxoMtsVst3EditorBridge.swift"
    )
    set_target_properties(OxoMtsEditor PROPERTIES
        XCODE_ATTRIBUTE_SWIFT_OBJC_BRIDGING_HEADER "${CMAKE_CURRENT_SOURCE_DIR}/source/editor/OxoMtsVst3Editor-Bridging-Header.h"
        XCODE_ATTRIBUTE_SWIFT_VERSION "5.0"
        XCODE_ATTRIBUTE_CLANG_ENABLE_OBJC_ARC "YES"
        XCODE_ATTRIBUTE_SWIFT_ACTIVE_COMPILATION_CONDITIONS "$(inherited) OXO_VST3"
    )
    target_include_directories(OxoMtsEditor PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/source/editor"
    )
endif()

target_include_directories(OxoMtsVST3 PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/.."
    "${CMAKE_CURRENT_SOURCE_DIR}/../third_party/nlohmann_json/include"
)

if(MSVC)
    target_compile_options(OxoMtsVST3 PRIVATE $<$<COMPILE_LANGUAGE:CXX>:/std:c++17>)
else()
    target_compile_options(OxoMtsVST3 PRIVATE $<$<COMPILE_LANGUAGE:CXX,OBJCXX>:-std=c++17>)
endif()

if(SMTG_MAC)
    target_link_libraries(OxoMtsVST3 PRIVATE sdk OxoMtsEditor
        "-framework AppKit"
        "-framework SwiftUI"
        "-framework Combine"
        "-framework CoreText"
        "-framework UniformTypeIdentifiers"
        "-framework QuartzCore"
    )
    set_target_properties(OxoMtsVST3 PROPERTIES
        "XCODE_ATTRIBUTE_GCC_OPTIMIZATION_LEVEL[variant=Release]" 2
        XCODE_ATTRIBUTE_LIBRARY_SEARCH_PATHS "$(TOOLCHAIN_DIR)/usr/lib/swift/macosx /usr/lib/swift $(inherited)"
        XCODE_ATTRIBUTE_ALWAYS_EMBED_SWIFT_STANDARD_LIBRARIES "NO"
    )

    smtg_target_add_plugin_resources(OxoMtsVST3
        RESOURCES
            ../Shared/Resources/Michroma-Regular.ttf
    )

    file(GLOB OXO_FACTORY_PRESETS CONFIGURE_DEPENDS
        "${CMAKE_CURRENT_SOURCE_DIR}/../Shared/Resources/Factory/Factory/*.oxm")
    if(OXO_FACTORY_PRESETS)
        smtg_target_add_plugin_resources(OxoMtsVST3
            RESOURCES ${OXO_FACTORY_PRESETS}
            OUTPUT_SUBDIRECTORY "Factory/Factory"
        )
    endif()
else()
    target_link_libraries(OxoMtsVST3 PRIVATE sdk)
endif()
