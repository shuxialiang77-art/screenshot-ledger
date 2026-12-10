@echo off
rem Run LedgerCore unit tests on Windows.
rem Uses scripts\swift-env.cmd (Swift 6.4 toolchain + MSVC + Windows SDK env)
setlocal
call "%~dp0swift-env.cmd"
rem Build from an ASCII junction: LLVM tools mishandle non-ASCII paths in response files
if not exist "D:\LedgerPkg" mklink /J "D:\LedgerPkg" "%~dp0..\Packages\LedgerCore"
cd /d "D:\LedgerPkg"
swift test %*
endlocal & exit /b %errorlevel%
