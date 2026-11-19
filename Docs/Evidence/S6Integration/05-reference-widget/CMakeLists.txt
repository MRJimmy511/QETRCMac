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

add_executable(binding_probe "${QETRC_ROOT}/Tests/QtReference/binding_probe.cpp")
target_link_libraries(binding_probe PRIVATE reference_core)
target_compile_options(binding_probe PRIVATE -include arm_acle.h)
target_link_options(binding_probe PRIVATE -Wl,-dead_strip)
add_executable(config_probe "${QETRC_ROOT}/Tests/QtReference/config_probe.cpp")
target_link_libraries(config_probe PRIVATE reference_core)
target_compile_options(config_probe PRIVATE -include arm_acle.h)
target_link_options(config_probe PRIVATE -Wl,-dead_strip)
add_executable(type_config_probe "${QETRC_ROOT}/Tests/QtReference/type_config_probe.cpp")
target_link_libraries(type_config_probe PRIVATE reference_core)
target_compile_options(type_config_probe PRIVATE -include arm_acle.h)
target_link_options(type_config_probe PRIVATE -Wl,-dead_strip)
add_executable(compat_semantics_probe "${QETRC_ROOT}/Tests/QtReference/compat_semantics_probe.cpp")
target_link_libraries(compat_semantics_probe PRIVATE reference_core)
target_compile_options(compat_semantics_probe PRIVATE -include arm_acle.h)
target_link_options(compat_semantics_probe PRIVATE -Wl,-dead_strip)
add_executable(train_time_probe "${QETRC_ROOT}/Tests/QtReference/train_time_probe.cpp")
target_link_libraries(train_time_probe PRIVATE reference_core)
target_compile_options(train_time_probe PRIVATE -include arm_acle.h)
target_link_options(train_time_probe PRIVATE -Wl,-dead_strip)

add_executable(algorithm_probe "${QETRC_ROOT}/Tests/QtReference/algorithm_probe.cpp")
target_link_libraries(algorithm_probe PRIVATE reference_core)
target_compile_options(algorithm_probe PRIVATE -include arm_acle.h)
target_link_options(algorithm_probe PRIVATE -Wl,-dead_strip)

add_executable(scene_probe "${QETRC_ROOT}/Tests/QtReference/scene_probe.cpp")
target_link_libraries(scene_probe PRIVATE reference_core)
target_compile_options(scene_probe PRIVATE -include arm_acle.h)
target_link_options(scene_probe PRIVATE -Wl,-dead_strip)

find_package(Qt6 REQUIRED COMPONENTS PrintSupport)
add_library(reference_widget STATIC
 "${QETRC_ROOT}/upstream/src/kernel/diagramwidget.cpp"
 "${QETRC_ROOT}/upstream/src/kernel/dragtimeinfowidget.cpp"
 "${QETRC_ROOT}/upstream/src/kernel/paintstationinfowidget.cpp"
 "${QETRC_ROOT}/upstream/src/util/qeballoomtip.cpp"
 "${QETRC_ROOT}/upstream/src/util/qeprogressthread.cpp")
set_target_properties(reference_widget PROPERTIES AUTOMOC ON AUTOMOC_PATH_PREFIX ON)
target_link_libraries(reference_widget PUBLIC reference_core Qt6::PrintSupport)
target_compile_options(reference_widget PRIVATE -ffunction-sections -fdata-sections -include arm_acle.h)
add_executable(widget_scene_probe "${QETRC_ROOT}/Tests/QtReference/scene_probe.cpp")
target_compile_definitions(widget_scene_probe PRIVATE S6_WIDGET)
target_compile_options(widget_scene_probe PRIVATE -include arm_acle.h)
target_link_libraries(widget_scene_probe PRIVATE reference_widget)
target_link_options(widget_scene_probe PRIVATE -Wl,-dead_strip)
# macOS /tmp resolves to /private/tmp; moc 6.7.3 emitted a relative source
# include one directory deeper than its chosen build alias. A search root at
# the autogen directory resolves that include without changing generated files.
target_include_directories(reference_widget PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/reference_widget_autogen")
