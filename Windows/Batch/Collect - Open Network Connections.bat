@echo off
REM SYNOPSIS:    Collect - Open Network Connections
REM DESCRIPTION: Lists all TCP and UDP connections and listening ports with the owning process ID (netstat -ano).
REM MODIFIES:    No
REM TIMEOUT:     60
REM EXIT CODES:  0 List printed | 1 netstat failed
setlocal

netstat -ano
if errorlevel 1 (
    echo ERROR: netstat failed
    exit /b 1
)
exit /b 0
