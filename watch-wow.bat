@echo off
chcp 65001 >nul
title WoW Process Monitor
pushd "%~dp0"
powershell -ExecutionPolicy Bypass -File ".\watch-wow.ps1"
popd
pause
