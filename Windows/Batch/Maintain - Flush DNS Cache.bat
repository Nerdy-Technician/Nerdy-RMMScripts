@echo off
REM SYNOPSIS:    Maintain - Flush DNS Cache
REM DESCRIPTION: Clears the Windows DNS resolver cache.
REM MODIFIES:    Yes
REM TIMEOUT:     30
REM EXIT CODES:  0 Cache flushed | 1 Failed
setlocal

ipconfig /flushdns >nul 2>&1
if errorlevel 1 (
    echo ERROR: ipconfig /flushdns failed ^(is the DNS Client service running?^)
    exit /b 1
)
echo OK: DNS resolver cache flushed
exit /b 0
