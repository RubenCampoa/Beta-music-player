cmake_minimum_required(VERSION 3.21)

project(BetaMusicPlayerQt VERSION 1.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
set(CMAKE_AUTOUIC ON)

find_package(Qt6 6.5 REQUIRED COMPONENTS Core Gui Widgets Qml Quick QuickControls2 Multimedia Network)

qt_add_executable(BetaMusicPlayerCpp
    main.cpp
    JsonListModel.cpp
    JsonListModel.h
    LyricParser.cpp
    LyricParser.h
    MusicBridge.cpp
    MusicBridge.h
    SpatialAudioPlayer.cpp
    SpatialAudioPlayer.h
    WindowsFrame.cpp
    WindowsFrame.h
    WebLoginWindow.cpp
    WebLoginWindow.h
)

if (WIN32)
    configure_file(version.rc.in version.rc @ONLY)
    target_sources(BetaMusicPlayerCpp PRIVATE ${CMAKE_CURRENT_BINARY_DIR}/version.rc)
endif()

target_include_directories(BetaMusicPlayerCpp PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}
    ${CMAKE_CURRENT_SOURCE_DIR}/../webview2/build/native/include
)

target_link_libraries(BetaMusicPlayerCpp PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Widgets
    Qt6::Qml
    Qt6::Quick
    Qt6::QuickControls2
    Qt6::Multimedia
    Qt6::Network
)
target_compile_definitions(BetaMusicPlayerCpp PRIVATE
    BETA_APP_VERSION="1.1.0-beta"
)

file(TO_CMAKE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/../netease_server.js" BETA_DEV_SIDECAR_PATH)
file(TO_CMAKE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/../app-icon.png" BETA_DEV_APP_ICON_PATH)
target_compile_definitions(BetaMusicPlayerCpp PRIVATE
    BETA_DEV_SIDECAR_PATH="${BETA_DEV_SIDECAR_PATH}"
    BETA_DEV_APP_ICON_PATH="${BETA_DEV_APP_ICON_PATH}"
)

if (WIN32)
    set_target_properties(BetaMusicPlayerCpp PROPERTIES WIN32_EXECUTABLE TRUE)
    target_link_libraries(BetaMusicPlayerCpp PRIVATE
        dwmapi
        user32
        crypt32
        ole32
        oleaut32
        mfplat
        mfreadwrite
        mfuuid
        "${CMAKE_CURRENT_SOURCE_DIR}/../webview2/build/native/x64/WebView2Loader.dll.lib"
    )
endif()

# 单元测试：覆盖歌词解析纯函数（parseLrc/parseYrc/filterQqLyricLines）。
enable_testing()
qt_add_executable(LyricsTest
    test/LyricsTest.cpp
    JsonListModel.cpp
    JsonListModel.h
    LyricParser.cpp
    LyricParser.h
    MusicBridge.cpp
    MusicBridge.h
    SpatialAudioPlayer.cpp
    SpatialAudioPlayer.h
)
target_include_directories(LyricsTest PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_compile_definitions(LyricsTest PRIVATE
    BETA_DEV_SIDECAR_PATH="${BETA_DEV_SIDECAR_PATH}"
)
target_link_libraries(LyricsTest PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Widgets
    Qt6::Multimedia
    Qt6::Network
)
if (WIN32)
    target_link_libraries(LyricsTest PRIVATE user32 crypt32 ole32 mfplat mfreadwrite mfuuid)
endif()
add_test(NAME LyricsTest COMMAND LyricsTest)
add_test(NAME SidecarTest COMMAND BetaMusicPlayerCpp --sidecar-self-test)
set_tests_properties(SidecarTest PROPERTIES TIMEOUT 20)

# 独立图形化安装向导（与主程序视觉语言一致的 Qt Quick 安装程序）。
qt_add_executable(BetaMusicInstaller
    installer_main.cpp
    InstallerBridge.cpp
    InstallerBridge.h
    WindowsFrame.cpp
    WindowsFrame.h
)
if (WIN32)
    target_sources(BetaMusicInstaller PRIVATE ${CMAKE_CURRENT_BINARY_DIR}/version.rc)
endif()
target_link_libraries(BetaMusicInstaller PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Widgets
    Qt6::Qml
    Qt6::Quick
    Qt6::QuickControls2
)
file(TO_CMAKE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/../installer_ui/InstallerMain.qml" BETA_DEV_INSTALLER_QML_PATH)
target_compile_definitions(BetaMusicInstaller PRIVATE
    BETA_APP_VERSION="1.1.0-beta"
    BETA_DEV_APP_ICON_PATH="${BETA_DEV_APP_ICON_PATH}"
    BETA_DEV_INSTALLER_QML_PATH="${BETA_DEV_INSTALLER_QML_PATH}"
)
if (WIN32)
    set_target_properties(BetaMusicInstaller PROPERTIES WIN32_EXECUTABLE TRUE)
    target_link_libraries(BetaMusicInstaller PRIVATE dwmapi user32)
endif()
