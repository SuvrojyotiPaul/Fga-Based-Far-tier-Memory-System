cmake_minimum_required(VERSION 3.16)
project(phase2_pager LANGUAGES CXX)

if(NOT CMAKE_SYSTEM_NAME STREQUAL "Linux")
    message(FATAL_ERROR "phase2_pager requires Linux userfaultfd support")
endif()

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

add_subdirectory(
    "${CMAKE_CURRENT_SOURCE_DIR}/../phase2_transport"
    "${CMAKE_CURRENT_BINARY_DIR}/phase2_transport_build"
)

add_executable(uffd_hello_pager src/uffd_hello_pager.cpp)
target_link_libraries(uffd_hello_pager PRIVATE pthread)

add_executable(uffd_get_pager src/uffd_get_pager.cpp)
target_link_libraries(uffd_get_pager PRIVATE pthread fm_transport)
set_target_properties(
    uffd_get_pager
    PROPERTIES
        BUILD_RPATH "$<TARGET_PROPERTY:fm_transport,INTERFACE_LINK_DIRECTORIES>"
        INSTALL_RPATH "$<TARGET_PROPERTY:fm_transport,INTERFACE_LINK_DIRECTORIES>"
)
