@echo off
REM SYNOPSIS:    Maintain - Clear Temp Files
REM DESCRIPTION: Deletes files and folders in the Windows and SYSTEM profile temp folders (optionally every user's); skips locked files and links.
REM MODIFIES:    Yes
REM TIMEOUT:     600
REM ENV:         INCLUDE_USER_TEMP=0   Set to 1 to also clean C:\Users\*\AppData\Local\Temp (user-writable; links there are removed, never followed)
REM EXIT CODES:  0 Temp folders cleaned (locked files and unsafe folders skipped) | 1 Failed
setlocal

if not defined INCLUDE_USER_TEMP set "INCLUDE_USER_TEMP=0"

if not defined SystemRoot (
    echo ERROR: SystemRoot is not defined
    exit /b 1
)

set "CLEANED=0"
set "SKIPPED=0"
call :CleanFolder "%SystemRoot%\Temp"
call :CleanFolder "%SystemRoot%\System32\config\systemprofile\AppData\Local\Temp"

if "%INCLUDE_USER_TEMP%"=="1" (
    for /d %%U in ("%SystemDrive%\Users\*") do (
        if exist "%%~U\AppData\Local\Temp\" call :CleanFolder "%%~U\AppData\Local\Temp"
    )
)

echo OK: cleaned %CLEANED% temp folder(s), skipped %SKIPPED% unsafe folder(s); files in use were left in place
exit /b 0

:CleanFolder
set "TARGET=%~f1"
REM Safety: never act on an empty path or a folder not named Temp
if "%~1"=="" goto :eof
if /i not "%~nx1"=="Temp" goto :eof
if not exist "%TARGET%\" goto :eof

REM Refuse the folder if it or its two parents (e.g. Local and AppData) are junctions/symlinks,
REM so a user cannot redirect SYSTEM's deletes to another location.
for %%P in ("%TARGET%" "%TARGET%\.." "%TARGET%\..\..") do (
    fsutil reparsepoint query "%%~fP" >nul 2>&1
    if not errorlevel 1 (
        echo   SKIPPED %TARGET%: %%~fP is a reparse point
        set /a SKIPPED+=1
        goto :eof
    )
)

REM Remove top-level links themselves without following them
for /f "delims=" %%L in ('dir /b /a:ld "%TARGET%" 2^>nul') do rd "%TARGET%\%%L" >nul 2>&1
for /f "delims=" %%L in ('dir /b /a:l-d "%TARGET%" 2^>nul') do del /f /q /a "%TARGET%\%%L" >nul 2>&1

REM Delete top-level files (non-recursive), then real subfolders; rd /s removes nested
REM junctions without following them
del /f /q /a "%TARGET%\*" >nul 2>&1
for /f "delims=" %%D in ('dir /b /a:d-l "%TARGET%" 2^>nul') do rd /s /q "%TARGET%\%%D" >nul 2>&1

set /a CLEANED+=1
echo   Cleaned %TARGET%
goto :eof
