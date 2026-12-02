@echo off
setlocal

REM | SCRIPT OTIMIZADO PARA ELIMINACAO DE ARQUIVOS TEMPORARIOS V4.1
REM | Análise e melhorias aplicadas para maior eficiência e legibilidade.
REM | Principais Melhorias:
REM | - Redução drástica da repetição de código usando sub-rotinas.
REM | - Consolidação de laços para percorrer os perfis de usuário apenas uma vez.
REM | - Uso de variáveis de ambiente (%SystemDrive%) para maior robustez.
REM | - Detecção dinâmica de perfis de navegadores (não limitado a "Profile 1-12").
REM | - Comandos agrupados para melhor performance.
REM | - Inclusao do comando para desativar a hibernacao e liberar espaco.
REM | - Adicao da limpeza da pasta Prefetch.
REM | - Removido o reinicio do Explorer (taskkill + start explorer.exe): ele travava a
REM |   tela no fim da limpeza. O Windows recria os caches do Explorer sozinho.

echo.
echo [INICIANDO LIMPEZA DE ARQUIVOS TEMPORARIOS]
echo ----------------------------------------------------

REM --- ETAPA 1: LIMPEZA DO SISTEMA E OTIMIZACOES ---
echo.
echo [+] Limpando Lixeira, arquivos temporarios do Windows e desativando hibernacao...
call :Clean_System

REM --- ETAPA 2: LIMPEZA DOS PERFIS DE USUARIO ---
echo.
echo [+] Limpando arquivos temporarios de TODOS os perfis de usuario...
REM O laco principal percorre os usuarios APENAS UMA VEZ.
for /d %%U in ("%SystemDrive%\Users\*") do (
    if exist "%%U\AppData\Local" (
        echo    - Processando perfil: %%~nxU
        call :Clean_User_Profile "%%U"
    )
)

echo.
echo ----------------------------------------------------
echo [LIMPEZA CONCLUIDA!]
echo.
pause
goto :eof

REM #####################################################################
REM #                    INICIO DAS SUB-ROTINAS                           #
REM #####################################################################

:Clean_System
    REM --- NOVO: Desativa a hibernacao para remover o arquivo hiberfil.sys ---
    powercfg.exe /hibernate off

    REM --- Lixeira e Temp do Windows ---
    PowerShell.exe -NoProfile -Command "Clear-RecycleBin -Force -ErrorAction SilentlyContinue"
    del /f /s /q "%SystemDrive%\Windows\Temp\*" >nul 2>nul
    del /f /s /q "%SystemDrive%\Windows\Logs\cbs\*.log" >nul 2>nul
    del /f /s /q "%SystemDrive%\Windows\Panther\*.log" >nul 2>nul
    del /f /s /q "%SystemDrive%\Windows\SoftwareDistribution\*.log" >nul 2>nul
    del /f /q "%SystemDrive%\Windows\setupact.log" >nul 2>nul
    
    REM --- NOVO: Limpeza da pasta Prefetch ---
    echo    - Limpando cache do Prefetch...
    del /f /s /q "%SystemRoot%\Prefetch\*" >nul 2>nul
    
    REM --- Logs de Aplicativos de Sistema ---
    del /f /s /q "%ProgramData%\VMware\logs\*.log" >nul 2>nul
    del /f /s /q "%ProgramFiles%\Google\Chrome\Application\SetupMetrics\*.pma" >nul 2>nul
    del /f /s /q "%ProgramFiles%\BraveSoftware\Brave-Browser\Application\SetupMetrics\*.pma" >nul 2>nul
    goto :eof

:Clean_User_Profile
    set "user_path=%~1"

    REM --- Finaliza processos para evitar arquivos bloqueados ---
    taskkill /F /IM "msedge.exe" >nul 2>nul
    taskkill /F /IM "chrome.exe" >nul 2>nul
    taskkill /F /IM "firefox.exe" >nul 2>nul
    taskkill /F /IM "vivaldi.exe" >nul 2>nul
    taskkill /F /IM "brave.exe" >nul 2>nul
    taskkill /F /IM "OneDrive.exe" >nul 2>nul

    REM --- Limpeza da Pasta Temp do Usuario ---
    del /f /s /q "%user_path%\AppData\Local\Temp\*" >nul 2>nul

    REM --- Limpeza Geral de Logs e Dumps ---
    del /f /s /q "%user_path%\AppData\Local\CrashDumps\*.dmp" >nul 2>nul
    del /f /s /q "%user_path%\AppData\Local\Microsoft\*.log" >nul 2>nul
    del /f /s /q "%user_path%\AppData\Local\Microsoft\Windows\Explorer\*.db" >nul 2>nul
    del /f /s /q "%user_path%\AppData\Local\Microsoft\Windows\WebCache\*.log" >nul 2>nul
    
    REM --- Limpeza de Aplicacoes Especificas ---
    call :Clean_Adobe "%user_path%"
    call :Clean_Spotify "%user_path%"
    call :Clean_OneDrive "%user_path%"
    call :Clean_TeamViewer "%user_path%"

    REM --- Limpeza dos Navegadores ---
    call :Clean_Browser "%user_path%\AppData\Local\Microsoft\Edge\User Data"
    call :Clean_Browser "%user_path%\AppData\Local\Google\Chrome\User Data"
    call :Clean_Browser "%user_path%\AppData\Local\Vivaldi\User Data"
    call :Clean_Browser "%user_path%\AppData\Local\BraveSoftware\Brave-Browser\User Data"
    
    REM --- Limpeza do Firefox (estrutura de pastas diferente) ---
    del /f /s /q "%user_path%\AppData\local\Mozilla\Firefox\Profiles\*.default-release\cache2\entries\*" >nul 2>nul
    del /f /s /q "%user_path%\AppData\local\Mozilla\Firefox\Profiles\*.default\cache2\entries\*" >nul 2>nul

    goto :eof

:Clean_Browser
    set "browser_data_path=%~1"
    if not exist "%browser_data_path%" goto :eof

    REM Itera dinamicamente sobre todos os perfis (Default, Guest Profile, Profile 1, Profile 2, etc.)
    for /d %%P in ("%browser_data_path%\Default", "%browser_data_path%\Guest Profile", "%browser_data_path%\Profile *") do (
        if exist "%%P" (
            del /f /s /q "%%P\Cache\Cache_Data\*" >nul 2>nul
            del /f /s /q "%%P\Code Cache\js\*" >nul 2>nul
            del /f /s /q "%%P\Code Cache\wasm\*" >nul 2>nul
            del /f /s /q "%%P\GPUCache\*" >nul 2>nul
            del /f /s /q "%%P\Service Worker\CacheStorage\*" >nul 2>nul
            del /f /s /q "%%P\Service Worker\Database\*" >nul 2>nul
            del /f /s /q "%%P\Service Worker\ScriptCache\*" >nul 2>nul
        )
    )
    goto :eof

:Clean_Adobe
    set "user_path=%~1"
    del /f /s /q "%user_path%\AppData\Roaming\Adobe\Common\Media Cache files\*" >nul 2>nul
    del /f /s /q "%user_path%\AppData\Roaming\Adobe\*.log" >nul 2>nul
    goto :eof

:Clean_Spotify
    set "user_path=%~1"
    del /f /s /q "%user_path%\AppData\Local\Spotify\Data\*" >nul 2>nul
    del /f /s /q "%user_path%\AppData\Local\Spotify\Browser\Cache\Cache_Data\*" >nul 2>nul
    del /f /s /q "%user_path%\AppData\Local\Spotify\Browser\GPUCache\*" >nul 2>nul
    goto :eof

:Clean_OneDrive
    set "user_path=%~1"
    del /f /s /q "%user_path%\AppData\Local\Microsoft\OneDrive\*.odl" >nul 2>nul
    del /f /s /q "%user_path%\AppData\Local\Microsoft\OneDrive\setup\logs\*.log" >nul 2>nul
    goto :eof

:Clean_TeamViewer
    set "user_path=%~1"
    del /f /s /q "%user_path%\AppData\Local\TeamViewer\EdgeBrowserControl\Persistent\*" >nul 2>nul
    goto :eof