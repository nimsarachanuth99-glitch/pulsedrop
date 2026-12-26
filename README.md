# PulseDrop

A premium, fast, **offline LAN file sharing app** inspired by LocalSend — built with **Flutter** for **Windows** and **Android**.

## Features
- **Auto-discover nearby devices** via UDP multicast (`224.0.0.167:53318`) & broadcast fallback, plus **Add by IP** for strict routers/hotspots
- **Multiple files & full folders** with preserved folder structure and streaming uploads
- **Drag & drop** staging on desktop
- **Live progress bar**, speed (MB/s), ETA, and cancel support
- **Clipboard / text & link sharing** with instant copy and optional auto-copy
- **QR Code instant connect** + built-in **Web Drop portal** (`http://<ip>:53317`) so even devices without the app can send & download files in a browser
- **Mobile QR scanner** (`mobile_scanner`)
- **Security**: Incoming transfer approval dialog, optional **6-digit PIN lock**, **Trusted Devices** list with auto-accept toggle, and path-traversal protection
- **Obsidian Aurora Dark** & **Crisp Alabaster Light** adaptive UI (sidebar rail on desktop, bottom navigation on phone)

## Build Windows `.exe`
On a Windows PC with Flutter & Visual Studio C++ Desktop workload installed:
```powershell
flutter pub get
flutter build windows --release
```
The compiled executable and runtime DLLs are generated at:
`build/windows/x64/runner/Release/pulsedrop.exe`

*(You can also push this repo to GitHub and run `.github/workflows/build_windows.yml` to get a ready-to-download Windows build artifact automatically.)*

## Build Android APK
```bash
flutter pub get
flutter build apk --release
```
Output APK:
`build/app/outputs/flutter-apk/app-release.apk`

## First-Time Windows Firewall Tip
When launching `pulsedrop.exe` on Windows for the first time, allow **Private networks** access so devices on your Wi-Fi can discover each other on:
- **TCP 53317** (file transfers & Quick Drop QR web portal)
- **UDP 53318** (auto-discovery)
