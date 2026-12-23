cmake_minimum_required(VERSION 3.16)
project(HarmonyPlay LANGUAGES CXX)
if(DEFINED PACKAGE_FIND_FILE)
    include(${PACKAGE_FIND_FILE})
endif()
set(CORE "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../../native/hypercar-core")
add_library(hp_link STATIC IMPORTED)
set_target_properties(hp_link PROPERTIES IMPORTED_LOCATION
    "${CORE}/target/aarch64-unknown-linux-ohos/release/libhp_link.a")
add_library(harmonyplay SHARED bridge.cpp lease.cpp media.cpp dashboard.cpp identity.cpp)
target_compile_features(harmonyplay PRIVATE cxx_std_17)
target_link_options(harmonyplay PRIVATE "-Wl,--no-undefined")
target_link_libraries(harmonyplay PRIVATE hp_link libace_napi.z.so libnet_connection.so
    libnative_media_venc.so libnative_media_codecbase.so libnative_media_core.so
    libnative_avscreen_capture.so libnative_window.so libEGL.so libGLESv2.so libhuks_ndk.z.so)
