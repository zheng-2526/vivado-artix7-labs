@echo off
setlocal
pushd "%~dp0"
set "VIVADO_EXE=vivado.bat"
if exist "C:\Xilinx\Vivado\2019.2\bin\vivado.bat" set "VIVADO_EXE=C:\Xilinx\Vivado\2019.2\bin\vivado.bat"
if exist "D:\Softwares\vivado\Vivado\2019.2\bin\vivado.bat" set "VIVADO_EXE=D:\Softwares\vivado\Vivado\2019.2\bin\vivado.bat"
call "%VIVADO_EXE%" -mode batch -nojournal -log build_vivado.log -source build.tcl
set "rc=%errorlevel%"
if "%rc%"=="0" (
  echo Output: build\14multi_cycle_sqrt_SW_STEP1.bit
) else (
  echo FAILED. Check build_vivado.log and the Vivado installation path in build.bat.
)
popd
pause
exit /b %rc%
