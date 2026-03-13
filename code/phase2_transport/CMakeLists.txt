cmake_minimum_required(VERSION 3.16)
project(fm_transport LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

set(
    FRONTPANEL_ROOT
    "${CMAKE_CURRENT_SOURCE_DIR}/../FrontPanel-Ubuntu24.04LTS-x64-5.3.6"
    CACHE PATH
    "Path to FrontPanel SDK root directory"
)
set(FRONTPANEL_API_DIR "${FRONTPANEL_ROOT}/API")

if(NOT EXISTS "${FRONTPANEL_API_DIR}/okFrontPanel.h")
    message(FATAL_ERROR "FrontPanel header not found: ${FRONTPANEL_API_DIR}/okFrontPanel.h")
endif()

add_library(fm_transport STATIC src/fm_transport.cpp)
set_target_properties(fm_transport PROPERTIES POSITION_INDEPENDENT_CODE ON)
target_include_directories(
    fm_transport
    PUBLIC
        ${CMAKE_CURRENT_SOURCE_DIR}/include
        ${FRONTPANEL_API_DIR}
)
target_link_directories(fm_transport PUBLIC ${FRONTPANEL_API_DIR})
target_link_libraries(fm_transport PUBLIC okFrontPanel dl)

add_executable(fm_transport_test src/fm_transport_test.cpp)
target_link_libraries(fm_transport_test PRIVATE fm_transport)
set_target_properties(
    fm_transport_test
    PROPERTIES
        BUILD_RPATH "${FRONTPANEL_API_DIR}"
        INSTALL_RPATH "${FRONTPANEL_API_DIR}"
)
