@echo off
rem Build, sign and install the patched Alza app on the connected iPhone (see scripts/deploy.sh).
wsl -d Ubuntu-24.04 --cd "%~dp0" bash scripts/deploy.sh %*
