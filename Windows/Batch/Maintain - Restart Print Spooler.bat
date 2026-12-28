@echo off
REM SYNOPSIS:    Maintain - Restart Print Spooler
REM DESCRIPTION: Restarts the Print Spooler service, optionally clearing stuck print jobs, and verifies it is running.
REM MODIFIES:    Yes
REM TIMEOUT:     120
REM ENV:         CLEAR_QUEUE=0   Set to 1 to delete all queued print jobs while the spooler is stopped
REM EXIT CODES:  0 Spooler restarted and running | 1 Failed
setlocal

if not defined CLEAR_QUEUE set "CLEAR_QUEUE=0"

sc query spooler >nul 2>&1
if errorlevel 1 (
    echo ERROR: Print Spooler service not found
    exit /b 1
)

sc query spooler | find "RUNNING" >nul
if not errorlevel 1 (
    net stop spooler /y >nul 2>&1
    if errorlevel 1 (
        echo ERROR: could not stop the Print Spooler service
        exit /b 1
    )
)

set "CLEARED="
if "%CLEAR_QUEUE%"=="1" (
    del /f /q "%SystemRoot%\System32\spool\PRINTERS\*" >nul 2>&1
    set "CLEARED= and print queue cleared"
)

net start spooler >nul 2>&1
sc query spooler | find "RUNNING" >nul
if errorlevel 1 (
    echo ERROR: Print Spooler service failed to start
    exit /b 1
)
echo OK: Print Spooler restarted%CLEARED%
exit /b 0
