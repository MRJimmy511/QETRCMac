cmake_minimum_required(VERSION 3.21)
project(S3FrozenReferenceCore LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 20)
if(NOT DEFINED QETRC_ROOT)
  message(FATAL_ERROR "Explicit frozen source root required")
endif()
find_package(Qt6 REQUIRED COMPONENTS Core Gui Widgets)
include("${QETRC_ROOT}/upstream/qETRC_version.cmake")
set(PROJECT_VERSION "${qETRC_VERSION_MAJOR}.${qETRC_VERSION_MINOR}.${qETRC_VERSION_PATCH}")
configure_file("${QETRC_ROOT}/upstream/version_predef.h.in" "${CMAKE_CURRENT_BINARY_DIR}/version_predef.h" @ONLY)
set_source_files_properties("${QETRC_ROOT}/upstream/src/mainwindow/version.cpp"
  PROPERTIES INCLUDE_DIRECTORIES "${CMAKE_CURRENT_BINARY_DIR}")
file(GLOB_RECURSE DOMAIN_SOURCES "${QETRC_ROOT}/upstream/src/data/*.cpp")
add_library(reference_core STATIC ${DOMAIN_SOURCES}
  "${QETRC_ROOT}/upstream/src/mainwindow/version.cpp"
  "${QETRC_ROOT}/upstream/src/util/utilfunc.cpp"
  "${QETRC_ROOT}/upstream/src/log/IssueManager.cpp"
  "${QETRC_ROOT}/upstream/src/log/IssueInfo.cpp"
  "${QETRC_ROOT}/upstream/src/log/PaintIssue.cpp"
  "${QETRC_ROOT}/upstream/src/log/GlobalLogger.cpp"
  "${QETRC_ROOT}/upstream/src/kernel/trainitem.cpp"
  "${QETRC_ROOT}/upstream/src/kernel/paintstationpointitem.cpp"
  "${QETRC_ROOT}/upstream/src/kernel/qemultilinepath.cpp")
target_include_directories(reference_core PUBLIC "${QETRC_ROOT}/upstream/src")
target_link_libraries(reference_core PUBLIC Qt6::Core Qt6::Gui Qt6::Widgets)
target_compile_options(reference_core PRIVATE -ffunction-sections -fdata-sections -include arm_acle.h)
add_executable(endpoint_probe "${QETRC_ROOT}/Docs/Evidence/S1Close001/official_endpoint_probe.cpp")
add_executable(time_integration_probe "${QETRC_ROOT}/Tests/QtReference/time_integration_probe.cpp")
foreach(probe endpoint_probe time_integration_probe)
  target_link_libraries(${probe} PRIVATE reference_core)
  target_compile_options(${probe} PRIVATE -include arm_acle.h)
  target_link_options(${probe} PRIVATE -Wl,-dead_strip)
endforeach()
