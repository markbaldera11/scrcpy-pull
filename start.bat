@echo off
setlocal enabledelayedexpansion

:: -----------------------
:: Config
:: -----------------------
set PHONE_PORT=5555
set REQUIRED_VERSION=3.3.2
set DEVFILE=devices_list.txt
set TMP_DEVICES=__devices_tmp.txt
set TMP_LIST=__devices_list.txt
set TMP_USB=__usb_only.txt
set SCRCPY_URL=https://github.com/Genymobile/scrcpy/releases/download/v%REQUIRED_VERSION%/scrcpy-win64-v%REQUIRED_VERSION%.zip
set SCRCPY_DIR=%~dp0scrcpy

:: -----------------------
:: Check scrcpy presence & auto-install if missing
:: -----------------------
where scrcpy >nul 2>&1
if %errorlevel% neq 0 (
    echo scrcpy not found. Installing scrcpy %REQUIRED_VERSION%...
    
    if not exist "%SCRCPY_DIR%" mkdir "%SCRCPY_DIR%"
    powershell -command ^
        "Invoke-WebRequest -Uri '%SCRCPY_URL%' -OutFile '%SCRCPY_DIR%\scrcpy.zip'" || (
            echo Failed to download scrcpy from GitHub.
            pause
            exit /b
        )

    echo Extracting scrcpy...
    powershell -command ^
        "Expand-Archive -Path '%SCRCPY_DIR%\scrcpy.zip' -DestinationPath '%SCRCPY_DIR%' -Force"

    set PATH=%SCRCPY_DIR%\scrcpy-win64-v%REQUIRED_VERSION%;%PATH%
    echo scrcpy installed successfully.
)

:: -----------------------
:: Check scrcpy version
:: -----------------------
for /f "tokens=2" %%v in ('scrcpy --version ^| findstr /b "scrcpy" 2^>nul') do set SCRCPY_VERSION=%%v
if "%SCRCPY_VERSION%"=="" set SCRCPY_VERSION=unknown
echo Found scrcpy version: %SCRCPY_VERSION%
if not "%SCRCPY_VERSION%"=="%REQUIRED_VERSION%" (
    echo ERROR: scrcpy %REQUIRED_VERSION% is required, but %SCRCPY_VERSION% is installed.
    pause
    exit /b
)

:: -----------------------
:: Main loop
:: -----------------------
:MAIN_LOOP
cls
echo ===========================================
echo  scrcpy device manager (select / add device)
echo ===========================================
call :refresh_devices
echo.
echo Options:
echo  [number]  - Launch scrcpy on that device
echo  A         - Add new device (USB TCP/IP / manual IP / Tailscale steps)
echo  R         - Refresh device list
echo  Q         - Quit
echo.
set /p CHOICE=Choose an option (number/A/R/Q): 

if /i "%CHOICE%"=="A" goto ADD_MENU
if /i "%CHOICE%"=="R" goto MAIN_LOOP
if /i "%CHOICE%"=="Q" goto END

:: Validate numeric selection
set NONNUM=
for /f "delims=0123456789" %%x in ("%CHOICE%") do set NONNUM=%%x
if defined NONNUM (
    echo Invalid choice. Press any key to continue...
    pause >nul
    goto MAIN_LOOP
)

if "%CHOICE%"=="" goto MAIN_LOOP
if %CHOICE% GTR %COUNT% (
    echo Invalid device number. Press any key to continue...
    pause >nul
    goto MAIN_LOOP
)

set SELECTED=!DEVICE[%CHOICE%]!
echo.
echo Launching scrcpy for %SELECTED% ...
scrcpy -s %SELECTED%
echo Press any key to return to menu...
pause >nul
goto MAIN_LOOP

:: -----------------------
:: Refresh device list
:: -----------------------
:refresh_devices
if exist %TMP_DEVICES% del %TMP_DEVICES% 2>nul
adb devices > %TMP_DEVICES% 2>nul

if exist %TMP_LIST% del %TMP_LIST% 2>nul
findstr "device$" %TMP_DEVICES% > %TMP_LIST% 2>nul

set COUNT=0
if exist %TMP_LIST% (
    for /f "usebackq tokens=1" %%d in ("%TMP_LIST%") do (
        set /a COUNT+=1
        set DEVICE[!COUNT!]=%%d
    )
)

:: Load saved devices too
if exist %DEVFILE% (
    for /f "usebackq tokens=1" %%d in ("%DEVFILE%") do (
        set /a COUNT+=1
        set DEVICE[!COUNT!]=%%d
    )
)

echo Detected + Saved devices: %COUNT%
if %COUNT% gtr 0 (
    for /l %%i in (1,1,%COUNT%) do (
        echo   %%i. !DEVICE[%%i]!
    )
) else (
    echo   (no devices detected)
)
exit /b

:: -----------------------
:: Add device menu
:: -----------------------
:ADD_MENU
cls
echo ===========================================
echo  Add new device — choose method
echo ===========================================
echo 1 - Enable TCP/IP on a USB-connected device (auto-detect IP & connect)
echo 2 - Connect by IP (enter IP or hostname)
echo 3 - Tailscale quick steps (how-to)
echo 4 - Back to main menu
echo.
set /p ADDCHOICE=Select (1-4): 

if "%ADDCHOICE%"=="1" goto ADD_USB
if "%ADDCHOICE%"=="2" goto ADD_MANUAL
if "%ADDCHOICE%"=="3" goto ADD_TAILSCALE
goto MAIN_LOOP

:: -----------------------
:: Add via USB
:: -----------------------
:ADD_USB
echo Detecting USB devices...
adb devices > %TMP_DEVICES% 2>nul
if exist %TMP_USB% del %TMP_USB% 2>nul
for /f "skip=1 tokens=1" %%u in (%TMP_DEVICES%) do (
    echo %%u | find ":" >nul
    if errorlevel 1 echo %%u>>%TMP_USB%
)

set USBCOUNT=0
if exist %TMP_USB% (
    for /f "usebackq tokens=1" %%a in ("%TMP_USB%") do (
        set /a USBCOUNT+=1
        set USBDEV[!USBCOUNT!]=%%a
    )
)

if %USBCOUNT%==0 (
    echo No USB ADB devices detected.
    pause
    goto ADD_MENU
)

echo USB devices found:
for /l %%i in (1,1,%USBCOUNT%) do echo   %%i. !USBDEV[%%i]!

set /p USBSEL=Choose a USB device (1-%USBCOUNT%): 
set NONNUM=
for /f "delims=0123456789" %%x in ("%USBSEL%") do set NONNUM=%%x
if defined NONNUM goto ADD_MENU
if %USBSEL% GTR %USBCOUNT% goto ADD_MENU

set CHOSEN_USB=!USBDEV[%USBSEL%]!
echo Enabling TCP/IP on %CHOSEN_USB% ...
adb -s %CHOSEN_USB% tcpip %PHONE_PORT%
timeout /t 2 >nul

:: Try to get Wi-Fi IP
set PHONE_IP=
for /f "tokens=2" %%i in ('adb -s %CHOSEN_USB% shell ip -f inet addr show wlan0 ^| findstr "inet "') do (
    for /f "tokens=1 delims=/" %%j in ("%%i") do set PHONE_IP=%%j
)

if "%PHONE_IP%"=="" (
    echo Could not auto-detect Wi-Fi IP.
    set /p PHONE_IP=Enter IP manually: 
)

if not "%PHONE_IP%"=="" (
    echo Connecting to %PHONE_IP%:%PHONE_PORT% ...
    adb connect %PHONE_IP%:%PHONE_PORT%
    echo %PHONE_IP%:%PHONE_PORT%>>%DEVFILE%
    echo Device saved to %DEVFILE%.
)
pause
goto MAIN_LOOP

:: -----------------------
:: Add manual IP
:: -----------------------
:ADD_MANUAL
set /p MANUAL_IP=Enter IP or hostname: 
if "%MANUAL_IP%"=="" goto ADD_MENU
echo %MANUAL_IP% | find ":" >nul
if errorlevel 1 set MANUAL_IP=%MANUAL_IP%:%PHONE_PORT%
adb connect %MANUAL_IP%
echo %MANUAL_IP%>>%DEVFILE%
echo Device saved.
pause
goto MAIN_LOOP

:: -----------------------
:: Tailscale helper
:: -----------------------
:ADD_TAILSCALE
cls
echo Use Tailscale:
echo - Install on phone + PC
echo - Note 100.x.x.x address
echo - Use Add by IP with that address
pause
goto MAIN_LOOP

:END
echo Goodbye.
endlocal
exit /b
