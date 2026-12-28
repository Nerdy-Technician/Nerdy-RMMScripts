@echo off
REM SYNOPSIS:    Check - Multi Host Ping Test
REM DESCRIPTION: Pings each configured host and alerts when none respond, or warns when only some respond.
REM MODIFIES:    No
REM TIMEOUT:     60
REM ENV:         PING_HOSTS=8.8.8.8,1.1.1.1,google.com   Comma-separated hosts to ping
REM ENV:         PING_COUNT=2   Echo requests sent to each host
REM EXIT CODES:  0 All hosts reachable | 1 No hosts reachable | 2 Some hosts unreachable
setlocal EnableDelayedExpansion

if not defined PING_HOSTS set "PING_HOSTS=8.8.8.8,1.1.1.1,google.com"
if not defined PING_COUNT set "PING_COUNT=2"

set "TOTAL=0"
set "FAILED=0"
set "RESULTS="
for %%H in ("%PING_HOSTS:,=" "%") do (
    if not "%%~H"=="" (
        set /a TOTAL+=1
        REM "TTL=" only appears in real echo replies, not in "Destination host unreachable"
        ping -n %PING_COUNT% -w 1000 %%~H 2>nul | find "TTL=" >nul
        if errorlevel 1 (
            set /a FAILED+=1
            set "RESULT_!TOTAL!=  %%~H: unreachable"
        ) else (
            set "RESULT_!TOTAL!=  %%~H: reachable"
        )
    )
)

if %TOTAL% EQU 0 (
    echo ERROR: PING_HOSTS is empty
    exit /b 1
)

set "STATUS=0"
if %FAILED% EQU %TOTAL% (
    echo ALERT: none of the %TOTAL% host^(s^) responded
    set "STATUS=1"
) else if %FAILED% GTR 0 (
    echo WARNING: %FAILED% of %TOTAL% host^(s^) did not respond
    set "STATUS=2"
) else (
    echo OK: all %TOTAL% host^(s^) responded
)
for /l %%I in (1,1,%TOTAL%) do echo !RESULT_%%I!
exit /b %STATUS%
