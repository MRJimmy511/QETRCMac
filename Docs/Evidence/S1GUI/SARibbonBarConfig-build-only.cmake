# Build-only namespace adapter for the documented v2.0.3 dependency package.
# No qETRC or SARibbon business source is changed.
include("/private/tmp/qetrc-s1gui.CRNlYw/deps/lib/cmake/SARibbonBar/SARibbonBarConfig.cmake")
if(TARGET SARibbonBar AND NOT TARGET SARibbonBar::SARibbonBar)
    add_library(SARibbonBar::SARibbonBar ALIAS SARibbonBar)
endif()
