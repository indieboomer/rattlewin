@echo off
rem Builds the C speed kernels with MSVC at /O2 and /O1, with no CRT.
rem   bench\speed\build-c-msvc.cmd [VCVARS64]
rem Output: build\speed\c-msvc-O2\<kernel>.exe, build\speed\c-msvc-O1\<kernel>.exe
setlocal enabledelayedexpansion
set VCVARS=%~1
if "%VCVARS%"=="" set VCVARS=C:\Program Files\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvars64.bat
call "%VCVARS%" >nul || exit /b 1
set SRC=%~dp0c
set OUT=%~dp0..\..\build\speed
rem /Oi- and /GS-: no intrinsic memset calls left unresolved, no security cookie (no CRT).
set LFLAGS=/nologo /entry:start /subsystem:console /nodefaultlib kernel32.lib /dynamicbase /nxcompat /incremental:no /Brepro
for %%O in (O2 O1) do (
  if exist "%OUT%\c-msvc-%%O" rmdir /s /q "%OUT%\c-msvc-%%O"
  mkdir "%OUT%\c-msvc-%%O"
  for %%K in (empty fib sieve collatz heapsort fnv matmul) do (
    cl /nologo /%%O /GS- /Gs1048576 /Brepro /c /Fo"%OUT%\c-msvc-%%O\%%K.obj" "%SRC%\%%K.c" >"%OUT%\c-msvc-%%O\%%K.cl.txt" 2>&1 || (echo cl failed: %%O %%K & type "%OUT%\c-msvc-%%O\%%K.cl.txt" & exit /b 1)
    link %LFLAGS% /out:"%OUT%\c-msvc-%%O\%%K.exe" "%OUT%\c-msvc-%%O\%%K.obj" >"%OUT%\c-msvc-%%O\%%K.link.txt" 2>&1 || (echo link failed: %%O %%K & type "%OUT%\c-msvc-%%O\%%K.link.txt" & exit /b 1)
  )
)
cl 2> "%OUT%\msvc-version.txt" >nul
exit /b 0
