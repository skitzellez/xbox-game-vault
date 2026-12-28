@echo off
rem Copyright (c) 2026 Skitzelles - part of Game Vault, https://github.com/skitzellez/xbox-game-vault
rem All rights reserved. Free to use, not to sell or change; see LICENSE on the page above.
rem Game Vault all-in-one setup: run on a Windows PC on the same network as the Xbox (Dev Mode).
rem It opens a window. With options (see GameVault-Setup.ps1), or when the window cannot open, it asks here instead.
title Game Vault Setup
if not "%~1"=="" goto text
echo.
echo   Starting Game Vault Setup. Keep this window open while it works.
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Setup Files\Setup-Window.ps1"
if %errorlevel%==0 exit /b
:text
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Setup Files\GameVault-Setup.ps1" %*
echo.
pause
