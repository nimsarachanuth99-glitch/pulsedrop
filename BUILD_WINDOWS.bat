@echo off
title PulseDrop - Windows Builder
echo ==========================================
echo   PulseDrop Windows Desktop App Builder
echo ==========================================
echo.

where flutter >nul 2>nul
if %errorlevel% neq 0 (
    echo [ERROR] Flutter is not installed or not in PATH.
    echo Please install Flutter for Windows: https://docs.flutter.dev/get-started/install/windows
    echo Also install Visual Studio 2022 with "Desktop development with C++".
    echo.
    pause
    exit /b 1
)

echo [1/2] Installing dependencies...
call flutter pub get
if %errorlevel% neq 0 (
    echo [ERROR] flutter pub get failed.
    pause
    exit /b 1
)

echo.
echo [2/2] Building PulseDrop Windows Release (.exe)...
call flutter build windows --release
if %errorlevel% neq 0 (
    echo [ERROR] Build failed. Make sure Visual Studio 2022 C++ Desktop workload is installed.
    pause
    exit /b 1
)

echo.
echo ==========================================
echo   BUILD SUCCESSFUL!
echo   Your app is at:
echo   build\windows\x64\runner\Release\pulsedrop.exe
echo ==========================================
echo.
start "" "build\windows\x64\runner\Release"
pause
