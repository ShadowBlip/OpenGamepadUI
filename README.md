> [!IMPORTANT]
> Remove this line to confirm you've reviewed this PR before submitting.

<h1 align="center">
  <img src="https://raw.githubusercontent.com/ShadowBlip/OpenGamepadUI/main/icon.svg" alt="OpenGamepadUI Logo" width="200">
  <br>
  Open Gamepad UI
</h1>

<p align="center">
  <a href="https://github.com/ShadowBlip/OpenGamepadUI/stargazers"><img src="https://img.shields.io/github/stars/ShadowBlip/OpenGamepadUI" /></a>
  <a href="https://github.com/ShadowBlip/OpenGamepadUI/commits/main"><img src="https://img.shields.io/github/last-commit/ShadowBlip/OpenGamepadUI.svg" /></a>
  <a href="https://github.com/ShadowBlip/OpenGamepadUI/blob/main/LICENSE"><img src="https://img.shields.io/github/license/ShadowBlip/OpenGamepadUI" /></a>
  <a href="https://discord.gg/Ea9ABXhtkv"><img alt="Discord" src="https://img.shields.io/discord/721211671124770837?label=discord" /></a>
  <br>
  <br>
  <img src="https://raw.githubusercontent.com/ShadowBlip/OpenGamepadUI/main/docs/assets/screenshot01.png" alt="OpenGamepadUI screenshot" width="80%">
  <p align="center" width="100%">
    <img src="https://raw.githubusercontent.com/ShadowBlip/OpenGamepadUI/main/docs/assets/screenshot02.png" alt="OpenGamepadUI screenshot" width="30%">
    <img src="https://raw.githubusercontent.com/ShadowBlip/OpenGamepadUI/main/docs/assets/screenshot03.png" alt="OpenGamepadUI screenshot" width="30%">
    <img src="https://raw.githubusercontent.com/ShadowBlip/OpenGamepadUI/main/docs/assets/screenshot04.png" alt="OpenGamepadUI screenshot" width="30%">
  </p>
</p>

## About

Open Gamepad UI is a free and open source game launcher and overlay written using the
[Godot Game Engine 4](https://godotengine.org/) designed with a gamepad native
experience in mind. Its goal is to provide an open and extendable foundation
to launch and play games. It also implements a gamepad input system that can allow
you to remap gamepad input to mouse and keyboard inputs.

> :warning: NOTE: This project is currently in the very early stages of development.

## Features

- In-game overlay menus
- Power tools (TDP control, SMT, etc.) through [PowerStation](https://github.com/ShadowBlip/PowerStation)
- Fully configurable gamepad input (buttons, axes, mouse & keyboard, etc.) through [InputPlumber](https://github.com/ShadowBlip/InputPlumber/)
- Per-game customizable gamepad profiles
- Launch games from multiple sources
- Automatic artwork downloading
- Plugin architecture
- Quick bar with expandable cards for controller lighting, performance, quick settings, and notifications
- Controller LED lighting through the HueSync Decky plugin: effect modes, colours, speed, brightness, and power button LED
- Device PIN lock with controller, touch, and keyboard entry, escalating wrong-PIN lockout, privacy mode for controller entry, and locking on suspend with re-lock on wake
- Screenshots of the focused game or the whole screen through hotkeys and pipe commands
- Audio settings with input device selection, microphone volume, and live device lists
- Battery charge limit and configurable inactivity dim, lock, and suspend behaviour
- Touch-friendly network and Bluetooth settings, including pairing controllers from the menu
- Pipe-command IPC for notifications (`ogui://notify`), popup menus (`ogui://ui`), and the lock (`ogui://lock`, `ogui://unlock`)

## Documentation

You can [read documentation](https://opengamepadui.readthedocs.io/) about how to use and develop for the project here:

- [Install Guide](https://opengamepadui.readthedocs.io/en/latest/documentation/getting-started/installation/)
- [User Guide](https://opengamepadui.readthedocs.io/en/latest/documentation/getting-started/usage/)
- [Developer Guide](https://opengamepadui.readthedocs.io/en/latest/documentation/contributing/building_from_source/)
- [Plugin Guide](https://opengamepadui.readthedocs.io/en/latest/documentation/plugins/introduction/)

## License

OpenGamepadUI is licensed under THE GNU GPLv3+. See [LICENSE](./LICENSE) for details.
