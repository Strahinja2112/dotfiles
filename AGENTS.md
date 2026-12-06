# Repository Guidelines

## Project Structure

This repository packages the Pebble desktop configuration for Omarchy. `hypr/` holds Hyprland Lua settings, while `omarchy/`, `foot/`, and `fastfetch/` hold shell, terminal, and system dashboard configuration. Quickshell plugins live under `plugins/denon.*/` with QML components, JavaScript models, and JSON manifests. Helper commands live in `local/bin/`, with supporting Python code in `local/share/`. Documentation images live in `docs/`, wallpapers in `wallpapers/`, and executable regression checks in `tests/`.

## Development Commands

There is no build step. Run these commands from the repository root:

- `bash -n install.sh && bash -n uninstall.sh` checks both scripts for Bash syntax errors.
- `./install.sh` applies the dotfiles on a working Omarchy installation and backs up the files it replaces.
- `./uninstall.sh --list` previews what the uninstaller will restore or remove.

## Style and Naming

Follow the surrounding file’s style. Use two-space indentation in Bash, Lua, and QML and four spaces in Python. Use PascalCase for QML component filenames such as `BarWidget.qml` and keep plugin directory names aligned with their manifest IDs. When updating installation paths, check that uninstall still restores or removes the corresponding files.

## Testing

- Run `./tests/install-keeps-dock.sh` for dock settings preservation and `./tests/uninstall.sh` for backup and restoration behavior. Both use temporary homes and stub system commands.
- Run `./tests/multi-monitor-workspaces.sh` for workspace indicator changes. It needs an Omarchy desktop with Hyprland and Quickshell and uses a nested session to verify the active workspace chip on each output.

Name new Bash checks after the behavior they cover, using lowercase words separated by hyphens.

## Commits and Pull Requests

When a prompt requests a repository change, commit the completed work before sending your final response. Include only changes related to that prompt. Skip the commit if the requested work is incomplete or produced no repository changes.

Use short, descriptive commit subjects that lead with the change, such as “Add isolated multi-monitor workspace test.” In pull requests, describe the affected desktop behavior, give the Omarchy version and checks you ran, and link related issues when available. Attach screenshots for visible bar or panel changes.
