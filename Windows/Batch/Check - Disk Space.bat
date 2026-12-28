@echo off
REM SYNOPSIS:    Check - Disk Space
REM DESCRIPTION: Reports free space on a drive and alerts when it drops below the minimum number of GB free.
REM MODIFIES:    No
REM TIMEOUT:     30
REM ENV:         DRIVE=C:         Drive letter to check
REM ENV:         MIN_FREE_GB=10   Alert below this many GB free
REM EXIT CODES:  0 OK | 1 Alert or drive not readable
setlocal EnableDelayedExpansion

if not defined DRIVE set "DRIVE=C:"
if not defined MIN_FREE_GB set "MIN_FREE_GB=10"

REM First line of fsutil output is the free byte count, e.g. "Total free bytes : 123,456,789,012 (114.9 GB)"
set "FREE="
for /f "tokens=1,* delims=:" %%A in ('fsutil volume diskfree %DRIVE% 2^>nul') do (
    if not defined FREE for /f "tokens=1" %%N in ("%%B") do set "FREE=%%N"
)
if not defined FREE (
    echo ERROR: could not read free space for %DRIVE%
    exit /b 1
)

REM Strip thousands separators, then drop the last 9 digits to get whole GB (10^9 bytes);
REM batch arithmetic is 32-bit so the full byte count cannot be used directly.
set "FREE=%FREE:,=%"
set "FREE=%FREE:.=%"
echo %FREE%| findstr /r "^[0-9][0-9]*$" >nul
if errorlevel 1 (
    echo ERROR: could not parse the free space value for %DRIVE%
    exit /b 1
)
set "FREE_GB=0"
if not "%FREE:~0,-9%"=="" set "FREE_GB=%FREE:~0,-9%"

if %FREE_GB% LSS %MIN_FREE_GB% (
    echo ALERT: %DRIVE% has %FREE_GB% GB free, below the %MIN_FREE_GB% GB minimum
    exit /b 1
)
echo OK: %DRIVE% has %FREE_GB% GB free (minimum %MIN_FREE_GB% GB)
exit /b 0
