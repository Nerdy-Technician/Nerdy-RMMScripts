@echo off
REM SYNOPSIS:    Security - Enable Firewall
REM DESCRIPTION: Turns Windows Firewall on for the Domain, Private and Public profiles and verifies it.
REM MODIFIES:    Yes
REM TIMEOUT:     30
REM EXIT CODES:  0 Firewall on or already on | 1 Failed
setlocal

netsh advfirewall show allprofiles state >nul 2>&1
if errorlevel 1 (
    echo ERROR: could not read Windows Firewall state ^(is the Windows Defender Firewall service running?^)
    exit /b 1
)

REM Each profile prints a "State   ON|OFF" line; ON/OFF are not localised
netsh advfirewall show allprofiles state | findstr /r /c:" OFF *$" >nul
if errorlevel 1 (
    echo OK: Windows Firewall is already on for all profiles
    exit /b 0
)

netsh advfirewall set allprofiles state on >nul
if errorlevel 1 (
    echo ERROR: netsh failed to enable Windows Firewall
    exit /b 1
)

netsh advfirewall show allprofiles state | findstr /r /c:" OFF *$" >nul
if not errorlevel 1 (
    echo ERROR: Windows Firewall is still off for at least one profile ^(a Group Policy may override it^)
    exit /b 1
)
echo OK: Windows Firewall enabled for all profiles
exit /b 0
