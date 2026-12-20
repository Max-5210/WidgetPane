# WidgetPane

> **Freedom on Widgets. Built up to your imagination.**
> Native macOS desktop widgets with Liquid Glass styling, a custom JSON widget engine, and onboard Neural AI live lyrics — **100% free with zero subscriptions or paywalls.**

## Overview

WidgetPane brings features typically locked behind paid subscriptions on other macOS widget apps into a completely free, open-source package. It features an onboard Neural Engine (NPU) powered live lyrics engine that adapts to any song—regardless of track naming or standard lyrics availability—and supports real-time synced lyrics across YouTube Music, SoundCloud, Spotify, Apple Music, and more. Out of the box, WidgetPane includes **32 built-in widgets** alongside full support for custom widgets ranging from Bitcoin graphs to weather and calendar integrations.

> **Note on Development:** This app is mostly vibecoded and built with AI, though every single feature has been thoroughly tested and verified.

## Showcase

### Desktop Themes

| Liquid Glass Dark | Liquid Glass Clear | Plain Black |
| :---: | :---: | :---: |
| ![Liquid Glass Dark](https://github.com/user-attachments/assets/81161667-a9d0-4fae-bfaa-4d790aaf7e60) | ![Liquid Glass Clear](https://github.com/user-attachments/assets/e74a2ff8-f1a0-4cf4-8af9-f0bd1b58281f) | ![Plain Black](https://github.com/user-attachments/assets/772d2ed5-e746-4304-969f-a35d12bd7df8) |

### Chrome Live Synced Lyrics

| Liquid Glass Clear (Chrome Playback) | Plain White (Chrome Playback) |
| :---: | :---: |
| ![Live Lyrics Glass](https://github.com/user-attachments/assets/1491bba4-bd9d-4962-a96f-d8499c0c8a7a) | ![Live Lyrics White](https://github.com/user-attachments/assets/ccba04d2-e692-4e0f-8ad5-aea3bba851fd) |

### Widget Gallery & Custom JSON Studio

| 32 Built-in Widgets & Controls | Desktop Grid Inspector | Custom JSON Widget Builder |
| :---: | :---: | :---: |
| ![Widget Gallery](https://github.com/user-attachments/assets/304317a2-cc51-4b92-994b-d317d862a320) | ![Desktop Canvas](https://github.com/user-attachments/assets/71e8ac29-1f97-40c2-8753-f6ca7821d9f6) | ![Custom JSON Studio](https://github.com/user-attachments/assets/27e78ffb-bb59-431f-9106-5253648e5826) |

## Features

- **32 Built-in Widgets:** Includes Music & Synced Lyrics, Weather, System Monitor, Battery, Stocks/Crypto graphs, Calendar/Google Integration, and more.
- **Custom Widget Engine:** Build, customize, and import your own custom JSON widgets for anything from live Bitcoin charts to custom system metrics and schedules.
- **Design & Themes:** Supports **Liquid Glass Clear**, **Liquid Glass Dark**, **Liquid Glass Tinted**, **Plain White**, **Plain Dark**, and **Custom Plain Backgrounds** with adjustable grid layouts.
- **Media & Audio:** Universal Now Playing controls, real-time audio visualizer, and synced lyrics across web browsers and desktop music apps.
- **Onboard Neural AI Lyrics:** Uses Apple Silicon's NPU to identify tracks and synchronize live lyrics accurately even on remixes, covers, or tracks without embedded metadata.

## Requirements

- **Architecture:** Apple Silicon (`arm64` — M1 chip or newer required)
- **OS:** macOS (Apple Silicon supported versions)

## Installation

### Download Release (Recommended)
1. Go to the [Releases](https://github.com/Max-5210/WidgetPane/releases) page.
2. Download the latest `WidgetPane.dmg`.
3. Open the `.dmg` and drag **WidgetPane** into your **Applications** folder.
4. **First Launch (Gatekeeper):** Because this app is unsigned, macOS Gatekeeper may block it on first launch. Right-click **WidgetPane** in Applications and select **Open** (or go to **System Settings → Privacy & Security** and click **Open Anyway**).
5. Open the app's **Permissions & Settings** menu and grant all requested permissions for full widget functionality.

### Build from Source
1. Clone the repository:
   ```bash
   git clone https://github.com/Max-5210/WidgetPane.git
   cd WidgetPane
   ```
2. Run the build script:
   ```bash
   ./build.sh
   ```

## Permissions Needed

To ensure every built-in and custom widget works properly, open **Settings → Permissions** inside WidgetPane after launching and grant the requested macOS permissions:
- **System Audio / Microphone:** Required for the live audio visualizer and onboard NPU song/lyrics synchronization.
- **Automation / Media Control:** Required to read Now Playing metadata and control playback across Spotify, Apple Music, and browsers.
- **Location / Network / Calendar:** Required for local weather, live market data, and Google/system calendar widgets.

## Credits & Acknowledgments

- Uses [media-control](https://github.com/ungive/media-control) by Jonas van den Berg for macOS media playback observation and control.

## License

This project is licensed under the **Creative Commons Attribution-NonCommercial 4.0 International (CC BY-NC 4.0)** license.

- **You are free to:** Fork, modify, remix, and share this project for any non-commercial purpose.
- **Restrictions:** Commercial use, reselling, or monetizing this software or derivative forks is strictly prohibited.
