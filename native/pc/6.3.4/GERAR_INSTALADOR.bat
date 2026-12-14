@echo off
setlocal
cd /d "%~dp0"
call npm install --no-audit --no-fund
if errorlevel 1 goto erro
call npm run check
if errorlevel 1 goto erro
call npm run build
if errorlevel 1 goto erro
if not exist "dist\MRG.Exterminador.de.Sinais.Setup.6.3.4.exe" goto erro
echo INSTALADOR GERADO. NAO PUBLIQUE ANTES DO TESTE.
explorer "%~dp0dist"
pause
exit /b 0
:erro
echo FALHA. Envie uma foto desta janela.
pause
exit /b 1
