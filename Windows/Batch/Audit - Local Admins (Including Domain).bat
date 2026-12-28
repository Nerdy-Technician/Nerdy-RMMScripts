@echo off
REM SYNOPSIS:    Audit - Local Admins (Including Domain)
REM DESCRIPTION: Lists members of the local Administrators group, including domain users and groups, minus the excluded built-in accounts.
REM MODIFIES:    No
REM TIMEOUT:     30
REM ENV:         EXCLUDE_USERS=Administrator,Guest,DefaultAccount,WDAGUtilityAccount   Comma-separated account names to leave out
REM EXIT CODES:  0 Members listed | 1 Could not read the group
setlocal EnableDelayedExpansion

if not defined EXCLUDE_USERS set "EXCLUDE_USERS=Administrator,Guest,DefaultAccount,WDAGUtilityAccount"

REM Look up the group by its well-known SID so this works on non-English Windows
set "GROUP="
for /f "usebackq tokens=* delims=" %%G in (`powershell.exe -NoProfile -NonInteractive -Command "(New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')).Translate([System.Security.Principal.NTAccount]).Value.Split('\')[-1]" 2^>nul`) do set "GROUP=%%G"
if not defined GROUP set "GROUP=Administrators"

set "TMPFILE=%TEMP%\localadmins_%RANDOM%%RANDOM%.txt"
net localgroup "%GROUP%" > "%TMPFILE%" 2>&1
if errorlevel 1 (
    echo ERROR: could not read the local group "%GROUP%"
    type "%TMPFILE%"
    del /q "%TMPFILE%" >nul 2>&1
    exit /b 1
)

REM Members are listed between the dashed separator line and the final status line
set "COUNT=0"
set "INLIST=0"
set "PREV="
for /f "usebackq tokens=* delims=" %%L in ("%TMPFILE%") do (
    set "LINE=%%L"
    if "!INLIST!"=="1" (
        if defined PREV call :AddMember "!PREV!"
        set "PREV=!LINE!"
    ) else (
        if "!LINE:~0,5!"=="-----" set "INLIST=1"
    )
)
del /q "%TMPFILE%" >nul 2>&1

echo OK: %COUNT% member(s) in local group "%GROUP%" (excluding: %EXCLUDE_USERS%)
for /l %%I in (1,1,%COUNT%) do echo !MEMBER_%%I!
exit /b 0

:AddMember
set "NAME=%~1"
REM Compare the account name without any DOMAIN\ prefix against the exclusion list
set "SHORT=%NAME%"
for %%S in ("%NAME:\=" "%") do set "SHORT=%%~S"
for %%E in ("%EXCLUDE_USERS:,=" "%") do (
    if /i "%%~E"=="%SHORT%" if /i "%NAME%"=="%SHORT%" goto :eof
    if /i "%%~E"=="%NAME%" goto :eof
)
set /a COUNT+=1
set "MEMBER_%COUNT%=%NAME%"
goto :eof
