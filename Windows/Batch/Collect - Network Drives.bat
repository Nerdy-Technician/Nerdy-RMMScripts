@echo off
REM SYNOPSIS:    Collect - Network Drives
REM DESCRIPTION: Lists persistent mapped network drives for every loaded user profile, plus mappings in the current (SYSTEM) session.
REM MODIFIES:    No
REM TIMEOUT:     30
REM EXIT CODES:  0 List printed (may be empty) | 1 Could not read the registry
setlocal EnableDelayedExpansion

REM Running as SYSTEM, "net use" only shows SYSTEM's own drives, so read each user's HKU\<SID>\Network key
reg query HKU >nul 2>&1
if errorlevel 1 (
    echo ERROR: could not read HKEY_USERS
    exit /b 1
)

set "FOUND=0"
for /f "tokens=* delims=" %%U in ('reg query HKU 2^>nul ^| findstr /r /c:"S-1-5-21-[0-9-]*$"') do (
    for /f "tokens=* delims=" %%D in ('reg query "%%U\Network" 2^>nul ^| findstr /i /b "HKEY_"') do (
        set "LETTER=%%~nxD"
        for /f "tokens=2,*" %%A in ('reg query "%%D" /v RemotePath 2^>nul ^| findstr /i /c:"RemotePath"') do (
            echo %%~nxU  !LETTER!:  %%B
            set "FOUND=1"
        )
    )
)
if "%FOUND%"=="0" echo No persistent mapped drives found for logged-on users

echo.
echo Current session (net use):
net use
exit /b 0
