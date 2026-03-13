cmake_minimum_required(VERSION 3.16)
project(torchrec_farmem_direct C)

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)

add_library(farmem_alloc_direct SHARED
    ../phase2_redis_direct/scaffold/farmem_alloc.c
)

target_include_directories(farmem_alloc_direct PRIVATE
    ../phase2_redis_direct/scaffold
    ../redis-src/src
)

target_link_libraries(farmem_alloc_direct PRIVATE
    dl
    pthread
)

set_target_properties(farmem_alloc_direct PROPERTIES
    OUTPUT_NAME "farmem_alloc_direct"
)
