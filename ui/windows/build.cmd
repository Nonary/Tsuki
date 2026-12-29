@echo off
setlocal
set "QT=%USERPROFILE%\sources\.tools\Qt\6.11.1\msvc2022_64\bin"
call "%USERPROFILE%\sources\.tools\vs-buildtools\VC\Auxiliary\Build\vcvars64.bat" || exit /b 1
set "PATH=%QT%;%PATH%"
cd /d "%~dp0"
if not exist out mkdir out
cd out
qmake ..\ui.pro || exit /b 1
nmake /nologo || exit /b 1
set "DEST=%USERPROFILE%\Network Share\Tsuki\UI"
if not exist "%DEST%" mkdir "%DEST%"
if not exist "%DEST%\core-plugins" mkdir "%DEST%\core-plugins"
copy /y release\core-plugins\core.launcher-ui.rcc "%DEST%\core-plugins\" || exit /b 1
copy /y release\core-plugins\launcher-ui.json "%DEST%\core-plugins\" || exit /b 1
if not exist "%DEST%\..\core-plugins" mkdir "%DEST%\..\core-plugins"
copy /y ..\..\..\backend-target\release\core-plugins\core.vrr.dll "%DEST%\..\core-plugins\" || exit /b 1
copy /y ..\..\..\backend-target\release\core-plugins\video-pacing.json "%DEST%\..\core-plugins\" || exit /b 1
if exist ..\..\..\backend-target\release\core-plugins\video-repair.json (
    for %%F in (core.video-repair.fsr3.dll video-repair.json) do (
        copy /y "..\..\..\backend-target\release\core-plugins\%%F" "%DEST%\..\core-plugins\" || exit /b 1
    )
    copy /y ..\..\..\backend-target\release\LICENSE-FidelityFX.txt "%DEST%\..\" || exit /b 1
)
copy /y release\Tsuki.exe "%DEST%\Tsuki.exe" || exit /b 1
if defined SDL3_DIR (
    copy /y "%SDL3_DIR%\lib\x64\SDL3.dll" "%DEST%\SDL3.dll" || exit /b 1
)
windeployqt --release --qmldir .. "%DEST%\Tsuki.exe" || exit /b 1
copy /y "%QT%\..\plugins\platforms\qoffscreen.dll" "%DEST%\platforms\" || exit /b 1
copy /y "%USERPROFILE%\sources\moonlight-qt\qmdnsengine\qmdnsengine\LICENSE.txt" "%DEST%\LICENSE-qmdnsengine.txt" || exit /b 1
copy /y ..\LICENSE "%DEST%\LICENSE" || exit /b 1
copy /y ..\assets\Inter-OFL.txt "%DEST%\Inter-OFL.txt" || exit /b 1
copy /y ..\assets\material\LICENSE "%DEST%\LICENSE-Material-Icons.txt" || exit /b 1
copy /y ..\LICENSE-PyroWave "%DEST%\LICENSE-PyroWave" || exit /b 1
copy /y ..\..\..\target\release\tsuki.exe "%DEST%\..\tsuki-ui-backend.exe" || exit /b 1
copy /y ..\..\..\sdk\modules\client\pyro\streaming-client-pyro.dll "%DEST%\..\streaming-client-pyro.dll" || exit /b 1
copy /y ..\..\..\target\release\tsuki.exe "%DEST%\..\tsuki.exe" || exit /b 1
if defined STREAMING_PEER_WORKER (
    if not exist "%DEST%\..\libexec" mkdir "%DEST%\..\libexec" || exit /b 1
    copy /y /b "%STREAMING_PEER_WORKER%" "%DEST%\..\libexec\streaming-peer-worker.exe" || exit /b 1
)
