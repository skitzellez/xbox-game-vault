@echo off
rem Copyright (c) 2026 Skitzelles - part of Game Vault, https://github.com/skitzellez/xbox-game-vault
rem All rights reserved. Free to use, not to sell or change; see LICENSE on the page above.
rem Shares a games folder with Game Vault on the Xbox (see Share-Games-With-Xbox.ps1).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Setup Files\Share-Games-With-Xbox.ps1"
