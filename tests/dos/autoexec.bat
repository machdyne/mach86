@echo off
path C:\
prompt $p$g
set BLASTER=A220 I7 D1 T3
mouse
echo.
if exist d:\sys\dos\boot.img goto shared
echo Mach86. D: is the FAT32 part of the card. MOUNT file.ISO puts a CD image on E:.
goto end
:shared
echo Mach86. D: and E: are the card's partitions. MOUNT file.ISO puts a CD image on F:.
:end
