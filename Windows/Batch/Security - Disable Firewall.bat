@echo off
REM SYNOPSIS:    Security - Disable Firewall
REM DESCRIPTION: WARNING - turns OFF Windows Firewall for all profiles, exposing the machine; only runs when CONFIRM_DISABLE_FIREWALL=YES.
REM MODIFIES:    Yes
REM TIMEOUT:     30
REM ENV:         CONFIRM_DISABLE_FIREWALL=NO   Must be set to YES to actually disable the firewall
REM EXIT CODES:  0 Firewall off or already off | 1 Not confirmed or failed
setlocal

if not defined CONFIRM_DISABLE_FIREWALL set "CONFIRM_DISABLE_FIREWALL=NO"

if /i not "%CONFIRM_DISABLE_FIREWALL%"=="YES" (
    echo ERROR: refusing to disable Windows Firewall; set CONFIRM_DISABLE_FIREWALL=YES to proceed
    exit /b 1
)

netsh advfirewall show allprofiles state >nul 2>&1
if errorlevel 1 (
    echo ERROR: could not read Windows Firewall state ^(is the Windows Defender Firewall service running?^)
    exit /b 1
)

REM Each profile prints a "State   ON|OFF" line; ON/OFF are not localised
netsh advfirewall show allprofiles state | findstr /r /c:" ON *$" >nul
if errorlevel 1 (
    echo OK: Windows Firewall is already off for all profiles
    exit /b 0
)

netsh advfirewall set allprofiles state off >nul
if errorlevel 1 (
    echo ERROR: netsh failed to disable Windows Firewall
    exit /b 1
)

netsh advfirewall show allprofiles state | findstr /r /c:" ON *$" >nul
if not errorlevel 1 (
    echo ERROR: Windows Firewall is still on for at least one profile ^(a Group Policy may enforce it^)
    exit /b 1
)
echo OK: Windows Firewall disabled for all profiles - WARNING: this machine is now unprotected
exit /b 0
