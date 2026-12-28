@echo off
REM SYNOPSIS:    Collect - System Info
REM DESCRIPTION: Prints key system details (host name, OS, memory, processor, domain, boot time) from systeminfo.
REM MODIFIES:    No
REM TIMEOUT:     120
REM EXIT CODES:  0 Details printed | 1 systeminfo failed
setlocal

set "OUT=%TEMP%\sysinfo_%RANDOM%%RANDOM%.txt"
systeminfo > "%OUT%" 2>&1
if errorlevel 1 (
    echo ERROR: systeminfo failed
    type "%OUT%"
    del /q "%OUT%" >nul 2>&1
    exit /b 1
)

findstr /b /c:"Host Name" /c:"OS Name" /c:"OS Version" /c:"System Manufacturer" /c:"System Model" /c:"System Type" /c:"Processor(s)" /c:"System Boot Time" /c:"Total Physical Memory" /c:"Available Physical Memory" /c:"Domain" /c:"Logon Server" "%OUT%"
REM Field names are localised; print the full report if none of the English names matched
if errorlevel 1 type "%OUT%"
del /q "%OUT%" >nul 2>&1
exit /b 0
