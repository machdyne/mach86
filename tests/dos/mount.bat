@echo off
if "%1"=="" goto usage
shsucdx /q /u >nul
shsucdhd /q /u >nul
set CDIMG=%1
set CDL=E
if exist d:\sys\dos\boot.img set CDL=F
if exist %1 goto have
if exist d:\%1 set CDIMG=d:\%1
if exist d:\%1 goto have
if exist e:\%1 set CDIMG=e:\%1
:have
shsucdhd /q /f:%CDIMG%
if errorlevel 1 goto failed
shsucdx /q /d:SHSU-CDH,%CDL%
echo %CDIMG% is on %CDL%:
set CDIMG=
set CDL=
goto end
:usage
echo usage: MOUNT file.ISO   (the CD image appears as the drive after
echo        the card's: E:, or F: on a card with two FAT32 partitions;
echo        a file not found here is looked for on D:, then E:)
goto end
:failed
echo MOUNT: could not use %CDIMG%
set CDIMG=
:end
