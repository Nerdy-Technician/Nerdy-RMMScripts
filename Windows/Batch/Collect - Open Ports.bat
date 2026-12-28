@echo off
REM SYNOPSIS:    Collect - Open Ports
REM DESCRIPTION: Lists listening TCP ports and bound UDP ports with the owning process ID.
REM MODIFIES:    No
REM TIMEOUT:     60
REM EXIT CODES:  0 List printed | 1 netstat failed
setlocal

set "OUT=%TEMP%\openports_%RANDOM%%RANDOM%.txt"
netstat -ano > "%OUT%" 2>&1
if errorlevel 1 (
    echo ERROR: netstat failed
    del /q "%OUT%" >nul 2>&1
    exit /b 1
)

REM Listening TCP sockets have a wildcard remote address (0.0.0.0:0 or [::]:0); this avoids
REM matching the localised "LISTENING" state text. UDP sockets are always shown.
echo   Proto  Local Address          Foreign Address        State           PID
findstr /l /c:" 0.0.0.0:0 " /c:" [::]:0 " /c:"  UDP " "%OUT%"
del /q "%OUT%" >nul 2>&1
exit /b 0
