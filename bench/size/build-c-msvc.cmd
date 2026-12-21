@echo off
rem Builds the CRT-free C references with MSVC (cl /O1 + link), in several variants.
rem   bench\size\build-c-msvc.cmd [VCVARS64]
rem Output: build\bench\c-msvc\<variant>\<program>.exe and build\bench\c-msvc\versions.txt
setlocal enabledelayedexpansion
set VCVARS=%~1
if "%VCVARS%"=="" set VCVARS=C:\Program Files\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvars64.bat
call "%VCVARS%" >nul || exit /b 1
set SRC=%~dp0c
set OUT=%~dp0..\..\build\bench\c-msvc
if exist "%OUT%" rmdir /s /q "%OUT%"
mkdir "%OUT%"
cl 2> "%OUT%\versions.txt" >nul
link /? 2>nul | findstr /b "Microsoft" >> "%OUT%\versions.txt"

rem Common: no CRT, no security cookie, no stack probes inserted below 1 MiB frames.
set CFLAGS=/nologo /O1 /GS- /Gs1048576 /Brepro /c
set LFLAGS=/nologo /entry:start /subsystem:console /nodefaultlib kernel32.lib /dynamicbase /nxcompat /highentropyva /largeaddressaware /incremental:no /Brepro

rem variant name | extra cl flags | extra link flags
call :variant plain "" ""
call :variant opt "/Gy" "/opt:ref /opt:icf"
call :variant merged "/Gy" "/opt:ref /opt:icf /merge:.rdata=.text /merge:.pdata=.text"
call :variant merged-noinfo "/Gy" "/opt:ref /opt:icf /merge:.rdata=.text /merge:.pdata=.text /emittoolversioninfo:no /emitpogophaseinfo"
rem /merge:.idata=.text is refused by LINK (LNK1272), so imports keep their own section.
exit /b 0

:variant
set NAME=%~1
mkdir "%OUT%\%NAME%"
for %%P in (exit42 hello) do (
  cl %CFLAGS% %~2 /Fo"%OUT%\%NAME%\%%P.obj" "%SRC%\%%P.c" >nul || (echo cl failed: %NAME% %%P & exit /b 1)
  link %LFLAGS% %~3 /out:"%OUT%\%NAME%\%%P.exe" "%OUT%\%NAME%\%%P.obj" >"%OUT%\%NAME%\%%P.link.txt" 2>&1 || (echo link failed: %NAME% %%P & type "%OUT%\%NAME%\%%P.link.txt")
)
for %%C in (0 255) do (
  cl %CFLAGS% %~2 /DEXIT_CODE=%%C /Fo"%OUT%\%NAME%\exit%%C.obj" "%SRC%\exit42.c" >nul
  link %LFLAGS% %~3 /out:"%OUT%\%NAME%\exit%%C.exe" "%OUT%\%NAME%\exit%%C.obj" >nul 2>&1
)
exit /b 0
