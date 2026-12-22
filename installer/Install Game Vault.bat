@echo off
rem Copyright (c) 2026 Skitzelles - part of Game Vault, https://github.com/skitzellez/xbox-game-vault
rem All rights reserved. Free to use, not to sell or change; see LICENSE on the page above.
rem Game Vault all-in-one setup: run on a Windows PC on the same network as the Xbox (Dev Mode).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Setup Files\GameVault-Setup.ps1" %*
echo.
pause
