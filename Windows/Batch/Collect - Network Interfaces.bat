@echo off
REM SYNOPSIS:    Collect - Network Interfaces
REM DESCRIPTION: Prints the full IP configuration of every network interface (ipconfig /all).
REM MODIFIES:    No
REM TIMEOUT:     30
REM EXIT CODES:  0 Configuration printed | 1 ipconfig failed
setlocal

ipconfig /all
if errorlevel 1 (
    echo ERROR: ipconfig failed
    exit /b 1
)
exit /b 0
