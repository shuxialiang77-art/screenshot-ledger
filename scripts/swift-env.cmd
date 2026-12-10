@echo off
rem Swift 6.4 Windows environment (mirrors what the swift.org installer sets)
set "SWIFTROOT=D:\Swift\Toolchain"
set "SDKROOT=%SWIFTROOT%\Platforms\6.4.0\Windows.platform\Developer\SDKs\Windows.sdk"
set "PATH=%SWIFTROOT%\Toolchains\6.4.0+Asserts\usr\bin;%SWIFTROOT%\Runtimes\6.4.0\usr\bin;%PATH%"
set "MSVC=D:\VS2022BuildTools\VC\Tools\MSVC\14.44.35207"
set "WINKIT=C:\Program Files (x86)\Windows Kits\10"
set "SDKVER=10.0.22621.0"
set "PATH=%PATH%;%MSVC%\bin\Hostx64\x64"
set "INCLUDE=%MSVC%\include;%WINKIT%\Include\%SDKVER%\ucrt;%WINKIT%\Include\%SDKVER%\um;%WINKIT%\Include\%SDKVER%\shared;%WINKIT%\Include\%SDKVER%\winrt"
set "LIB=%MSVC%\lib\x64;%WINKIT%\Lib\%SDKVER%\ucrt\x64;%WINKIT%\Lib\%SDKVER%\um\x64"
exit /b 0
