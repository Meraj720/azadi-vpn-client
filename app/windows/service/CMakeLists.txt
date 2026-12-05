cmake_minimum_required(VERSION 3.14)
project(azadi_vpn_service LANGUAGES CXX)

add_executable(AzadiVpnService WIN32
  "core_runner.cpp"
  "main.cpp"
  "mini_json.cpp"
  "pipe_server.cpp"
  "AzadiVpnService.rc"
)

apply_standard_settings(AzadiVpnService)

target_compile_definitions(AzadiVpnService PRIVATE "NOMINMAX" "WIN32_LEAN_AND_MEAN")
if(DEFINED FLUTTER_VERSION)
  target_compile_definitions(AzadiVpnService PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
endif()
if(DEFINED FLUTTER_VERSION_MAJOR)
  target_compile_definitions(AzadiVpnService PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
endif()
if(DEFINED FLUTTER_VERSION_MINOR)
  target_compile_definitions(AzadiVpnService PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
endif()
if(DEFINED FLUTTER_VERSION_PATCH)
  target_compile_definitions(AzadiVpnService PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
endif()
if(DEFINED FLUTTER_VERSION_BUILD)
  target_compile_definitions(AzadiVpnService PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")
endif()

target_link_libraries(AzadiVpnService PRIVATE
  "advapi32.lib"
  "fwpuclnt.lib"
  "iphlpapi.lib"
  "ole32.lib"
  "shell32.lib"
  "ws2_32.lib"
)
