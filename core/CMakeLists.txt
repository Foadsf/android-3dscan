cmake_minimum_required(VERSION 3.18)
project(scan3d_core VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE Release)
endif()

option(SCAN3D_BUILD_TESTS "Build the core unit tests" ON)
option(SCAN3D_BUILD_CAPI "Build the shared C API library used by the Python tools" ON)
option(SCAN3D_VULKAN "Build the Vulkan compute backend (needs Vulkan headers; loads the loader at run time)" ON)

set(SCAN3D_CORE_SOURCES
  src/crc32.cpp
  src/mcap_writer.cpp
  src/capture.cpp
  src/census.cpp
)
foreach(extra src/geometry.cpp src/sgm.cpp src/tsdf.cpp src/ply.cpp src/photometric.cpp src/gating.cpp)
  if(EXISTS ${CMAKE_CURRENT_SOURCE_DIR}/${extra})
    list(APPEND SCAN3D_CORE_SOURCES ${extra})
  endif()
endforeach()

add_library(scan3d_core STATIC ${SCAN3D_CORE_SOURCES})
target_include_directories(scan3d_core PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/include)
set_target_properties(scan3d_core PROPERTIES POSITION_INDEPENDENT_CODE ON)
if(WIN32)
  target_compile_definitions(scan3d_core PUBLIC _CRT_SECURE_NO_WARNINGS _USE_MATH_DEFINES)
endif()
if(MSVC)
  target_compile_options(scan3d_core PRIVATE /W4 /permissive-)
else()
  target_compile_options(scan3d_core PRIVATE -Wall -Wextra -Wpedantic)
endif()

if(SCAN3D_BUILD_CAPI AND EXISTS ${CMAKE_CURRENT_SOURCE_DIR}/src/c_api.cpp)
  add_library(scan3d SHARED src/c_api.cpp)
  target_link_libraries(scan3d PRIVATE scan3d_core)
  target_compile_definitions(scan3d PRIVATE SCAN3D_BUILDING_CAPI)
  set_target_properties(scan3d PROPERTIES CXX_VISIBILITY_PRESET hidden)
endif()

if(SCAN3D_BUILD_TESTS)
  enable_testing()
  if(EXISTS ${CMAKE_CURRENT_SOURCE_DIR}/tests/CMakeLists.txt)
    add_subdirectory(tests)
  endif()
endif()

if(SCAN3D_VULKAN AND EXISTS ${CMAKE_CURRENT_SOURCE_DIR}/vulkan/CMakeLists.txt)
  add_subdirectory(vulkan)
endif()
