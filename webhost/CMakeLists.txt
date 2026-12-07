# AnyPlay 165: хост гри в браузері (див. main.cpp)
find_package(Qt6 REQUIRED COMPONENTS Core Network)
find_package(Opus REQUIRED)
add_executable(anyplay-webhost
	main.cpp
	${CMAKE_SOURCE_DIR}/gui/src/anyplaylivemedia.cpp
	${CMAKE_SOURCE_DIR}/gui/include/anyplaylivemedia.h)
target_include_directories(anyplay-webhost PRIVATE ${CMAKE_SOURCE_DIR}/gui/include ${Opus_INCLUDE_DIRS})
set_target_properties(anyplay-webhost PROPERTIES CXX_STANDARD 17 CXX_STANDARD_REQUIRED ON AUTOMOC OFF)
target_link_libraries(anyplay-webhost chiaki-lib Qt6::Core Qt6::Network LibDataChannel::LibDataChannelStatic ${Opus_LIBRARIES})
install(TARGETS anyplay-webhost RUNTIME DESTINATION bin)
