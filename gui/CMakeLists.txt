
set(CMAKE_INCLUDE_CURRENT_DIR ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)

if(APPLE)
	enable_language(OBJCXX)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Concurrent Svg Qml Quick Widgets Network)
if(Qt6_VERSION VERSION_GREATER_EQUAL "6.10.0")
	find_package(Qt6 REQUIRED COMPONENTS GuiPrivate)
endif()

find_package(Qt6 COMPONENTS WebEngineQuick)
find_package(Qt6 COMPONENTS DBus)

if(WIN32)
	add_definitions(-DWIN32_LEAN_AND_MEAN -DNOMINMAX)   # без макросів min/max з windows.h: інакше std::min у заголовках не збирається
endif()

set(SOURCE_FILES
	include/exception.h
	src/main.cpp
	include/discoverymanager.h
	src/discoverymanager.cpp
	include/streamsession.h
	src/streamsession.cpp
	include/anyplayinput.h
	src/anyplayinput.cpp
	include/anyplaykeyhints.h
	src/anyplaykeyhints.cpp
	include/anyplaycinema.h
	src/anyplaycinema.cpp
	include/anyplaybthaptics.h
	src/anyplaybthaptics.cpp
	include/anyplaymaplocator.h
	src/anyplaymaplocator.cpp
	include/anyplayroute.h
	src/anyplayroute.cpp
	include/anyplaycloud.h
	src/anyplaycloud.cpp
	include/anyplayi18n.h
	src/anyplayi18n.cpp
	include/anyplaybrowser.h
	src/anyplaybrowser.cpp
	include/anyplaypatch.h
	src/anyplaypatch.cpp
	include/anyplayupdater.h
	src/anyplayupdater.cpp
	include/anyplayspeedtest.h
	src/anyplayspeedtest.cpp
	include/anyplaylive.h
	src/anyplaylive.cpp
	include/sessionlog.h
	src/sessionlog.cpp
	include/settings.h
	src/settings.cpp
	include/host.h
	src/host.cpp
	res/resources.qrc
	include/controllermanager.h
	src/controllermanager.cpp
	include/psnaccountid.h
	src/psnaccountid.cpp
	include/psntoken.h
	src/psntoken.cpp
	include/jsonrequester.h
	src/jsonrequester.cpp
	src/qml/qml.qrc
	include/qmlmainwindow.h
	src/qmlmainwindow.cpp
	include/qmlbackend.h
	src/qmlbackend.cpp
	include/qmlcontroller.h
	src/qmlcontroller.cpp
	include/qmlsettings.h
	src/qmlsettings.cpp
	include/qmlsvgprovider.h
	src/qmlsvgprovider.cpp
	include/systemdinhibit.h
	src/systemdinhibit.cpp
	)
set(RESOURCE_FILES "")

if(APPLE)
	list(APPEND RESOURCE_FILES "chiaking.icns")
elseif(WIN32)
	configure_file(
		${CMAKE_CURRENT_SOURCE_DIR}/chiaking.rc.in
		${CMAKE_CURRENT_SOURCE_DIR}/chiaking.rc
		@ONLY)
	list(APPEND RESOURCE_FILES "chiaking.rc")
endif()

# AnyPlay 116: медіа трансляції (без неї Chiaki.live є, але каже, що в цій збірці трансляції немає)
if(ANYPLAY_LIVE)
	list(APPEND SOURCE_FILES
		include/anyplaylivemedia.h
		src/anyplaylivemedia.cpp
		include/anyplayvoice.h
		include/anyplaypacedupload.h
		src/anyplayvoice.cpp
		include/anyplayrecorder.h
		src/anyplayrecorder.cpp
		include/anyplayscreencast.h
		src/anyplayscreencast.cpp
	)
endif()

if(CHIAKI_ENABLE_STEAMDECK_NATIVE AND LINUX)
	list(APPEND SOURCE_FILES
		include/sdinputcontext.h
		src/sdinputcontext.cpp
	)
endif()

if(APPLE)
	list(APPEND SOURCE_FILES
		include/macMicPermission.h
		src/macMicPermission.m
		include/macWakeSleep.h
		src/macWakeSleep.cpp
		include/macMouseLook.h
		src/macMouseLook.m
		include/macTrackpadHaptic.h
		src/macTrackpadHaptic.m
	)
	set_source_files_properties(src/macMouseLook.m PROPERTIES COMPILE_FLAGS "-fobjc-arc")
elseif(WIN32)
	list(APPEND SOURCE_FILES
		include/windowsWakeSleep.h
		src/windowsWakeSleep.cpp
	)
endif()

add_executable(chiaki WIN32
		${RESOURCE_FILES}
		${SOURCE_FILES}
)
target_include_directories(chiaki PRIVATE include)

# AnyPlay: номер збірки — один на всі платформи, лежить у anyplay-build.txt у корені репозиторію.
# Сервер порівнює його з опублікованим оновленням, тож без файлу збирати не можна.
set(ANYPLAY_BUILD_FILE "${CMAKE_CURRENT_SOURCE_DIR}/../anyplay-build.txt")
if(NOT EXISTS "${ANYPLAY_BUILD_FILE}")
	message(FATAL_ERROR "Не знайдено ${ANYPLAY_BUILD_FILE} з номером збірки AnyPlay")
endif()
file(READ "${ANYPLAY_BUILD_FILE}" ANYPLAY_BUILD)
string(STRIP "${ANYPLAY_BUILD}" ANYPLAY_BUILD)
if(NOT ANYPLAY_BUILD MATCHES "^[1-9][0-9]*$")
	message(FATAL_ERROR "У ${ANYPLAY_BUILD_FILE} має бути лише номер збірки (ціле число), а там: '${ANYPLAY_BUILD}'")
endif()
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${ANYPLAY_BUILD_FILE}")
message(STATUS "AnyPlay build: ${ANYPLAY_BUILD}")
target_compile_definitions(chiaki PRIVATE ANYPLAY_BUILD_NUMBER=${ANYPLAY_BUILD})

add_library(placebo-libav-impl src/libav_impl.c)
target_link_libraries(placebo-libav-impl PkgConfig::LIBPLACEBO FFMPEG::avcodec FFMPEG::avutil FFMPEG::avformat)
target_link_libraries(chiaki PkgConfig::LIBPLACEBO placebo-libav-impl)

target_link_libraries(chiaki chiaki-lib)
if(CHIAKI_ENABLE_CLI)
	add_definitions(-DCHIAKI_ENABLE_CLI)
	target_link_libraries(chiaki chiaki-cli-lib)
endif()

# 188: швидкі оновлення перевіряють підпис (Ed25519) через OpenSSL — та сама бібліотека, що й у chiaki-lib
if(NOT CHIAKI_LIB_ENABLE_MBEDTLS AND NOT CHIAKI_LIB_OPENSSL_EXTERNAL_PROJECT)
	find_package(OpenSSL QUIET)
	if(OPENSSL_FOUND)
		target_link_libraries(chiaki OpenSSL::Crypto)
	endif()
endif()
target_link_libraries(chiaki Qt::Core Qt::Gui Qt::GuiPrivate Qt::Concurrent Qt::Svg Qt::Qml Qt::Quick Qt::Widgets Qt::Network)
if (${Qt6DBus_FOUND} AND NOT WIN32)
	target_link_libraries(chiaki Qt::DBus)
if (NOT APPLE)
	target_compile_definitions(chiaki PRIVATE CHIAKI_HAVE_DBUS)
endif()
endif()
if (${Qt6WebEngineQuick_FOUND})
	target_link_libraries(chiaki Qt::WebEngineQuick)
	target_compile_definitions(chiaki PRIVATE CHIAKI_HAVE_WEBENGINE)
endif()
target_link_libraries(chiaki SDL2::SDL2)
if(ANYPLAY_LIVE)
	# 118: відео й звук гри пересилаються як є (нічого не кодуємо); Opus — лише мікрофон гравця й голоси глядачів
	find_package(Opus REQUIRED)
	target_link_libraries(chiaki LibDataChannel::LibDataChannelStatic ${Opus_LIBRARIES})
	# 188: запис гри у файл (MP4: відео як є, звук гри в AAC)
	target_link_libraries(chiaki FFMPEG::avcodec FFMPEG::avutil FFMPEG::avformat)
	target_include_directories(chiaki PRIVATE ${Opus_INCLUDE_DIRS})
	target_compile_definitions(chiaki PRIVATE ANYPLAY_HAVE_LIVE)
	message(STATUS "AnyPlay live: enabled")
else()
	message(STATUS "AnyPlay live: disabled (ANYPLAY_LIVE=OFF)")
endif()
if(CHIAKI_ENABLE_SPEEX)
  target_link_libraries(chiaki PkgConfig::SpeexDSP)
  target_compile_definitions(chiaki PRIVATE CHIAKI_GUI_ENABLE_SPEEX)
endif()
if(CHIAKI_GUI_ENABLE_SDL_GAMECONTROLLER)
	target_compile_definitions(chiaki PRIVATE CHIAKI_GUI_ENABLE_SDL_GAMECONTROLLER)
endif()
if(CHIAKI_ENABLE_SETSU)
	target_link_libraries(chiaki setsu)
	target_compile_definitions(chiaki PRIVATE CHIAKI_GUI_ENABLE_SETSU)
endif()
if(CHIAKI_ENABLE_STEAMDECK_NATIVE)
	target_link_libraries(chiaki sdeck)
	target_compile_definitions(chiaki PRIVATE QT_STATICPLUGIN CHIAKI_GUI_ENABLE_STEAMDECK_NATIVE)
endif()
if(CHIAKI_ENABLE_STEAM_SHORTCUT)
	target_link_libraries(chiaki cpp-steam-tools)
	target_compile_definitions(chiaki PRIVATE CHIAKI_GUI_ENABLE_STEAM_SHORTCUT)
endif()
if(NOT CHIAKI_ENABLE_FFMPEG_DECODER)
	message(FATAL_ERROR "Chiaki GUI requires CHIAKI_ENABLE_FFMPEG_DECODER=ON")
endif()
if(APPLE)
	target_link_libraries(chiaki "-framework AVFoundation" "-framework IOKit" "-framework AppKit" "-framework ApplicationServices" "-framework GameController")
endif()

# set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} -fanalyzer")
set_target_properties(chiaki PROPERTIES
		MACOSX_BUNDLE TRUE
		MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/MacOSXBundleInfo.plist.in"
		MACOSX_BUNDLE_BUNDLE_NAME AnyPlay
		MACOSX_BUNDLE_BUNDLE_VERSION ${CHIAKI_VERSION}
		MACOSX_BUNDLE_COPYRIGHT "thestr4ng3r (AGPLv3)"
		MACOSX_BUNDLE_GUI_IDENTIFIER "org.streetpea.chiaking"
		MACOSX_BUNDLE_ICON_FILE chiaking.icns
		RESOURCE "${RESOURCE_FILES}")

install(TARGETS chiaki
		RUNTIME DESTINATION bin
		BUNDLE DESTINATION bin)
install(FILES chiaking.desktop DESTINATION share/applications)
install(FILES chiaking.png DESTINATION share/icons/hicolor/512x512/apps)
install(FILES io.github.streetpea.Chiaki4deck.appdata.xml DESTINATION share/metainfo)
