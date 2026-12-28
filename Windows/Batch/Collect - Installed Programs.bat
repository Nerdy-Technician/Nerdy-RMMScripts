@echo off
REM SYNOPSIS:    Collect - Installed Programs
REM DESCRIPTION: Lists installed programs and versions from the machine-wide 64-bit and 32-bit Uninstall registry keys.
REM MODIFIES:    No
REM TIMEOUT:     120
REM EXIT CODES:  0 List printed | 1 Could not read the registry
setlocal EnableDelayedExpansion

set "OUT=%TEMP%\installed_%RANDOM%%RANDOM%.txt"
type nul > "%OUT%"

for %%R in (
    "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall"
    "HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall"
) do (
    for /f "tokens=* delims=" %%K in ('reg query "%%~R" 2^>nul ^| findstr /i /b "HKEY_"') do call :ReadKey "%%K"
)

for %%F in ("%OUT%") do set "SIZE=%%~zF"
if "%SIZE%"=="0" (
    del /q "%OUT%" >nul 2>&1
    echo ERROR: no installed programs found in the registry
    exit /b 1
)

sort "%OUT%"
del /q "%OUT%" >nul 2>&1
exit /b 0

:ReadKey
set "NAME="
set "VERSION="
set "SYSCOMP="
for /f "tokens=2,*" %%A in ('reg query "%~1" /v DisplayName 2^>nul ^| findstr /i /c:"DisplayName"') do set "NAME=%%B"
if not defined NAME goto :eof
for /f "tokens=2,*" %%A in ('reg query "%~1" /v SystemComponent 2^>nul ^| findstr /i /c:"SystemComponent"') do set "SYSCOMP=%%B"
if "%SYSCOMP%"=="0x1" goto :eof
for /f "tokens=2,*" %%A in ('reg query "%~1" /v DisplayVersion 2^>nul ^| findstr /i /c:"DisplayVersion"') do set "VERSION=%%B"
>> "%OUT%" echo !NAME!  !VERSION!
goto :eof
