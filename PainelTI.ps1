<#
  Painel de Suporte da TI
  ----------------------------------------
  Uso exclusivo da TI. Rodar como administrador (o "Painel TI.bat" já pede).
  Quando a TI entra com a própria conta de admin no PC de outra pessoa, o Windows
  roda o script com o perfil da TI. Por isso as limpezas e o cache do Teams agem
  no perfil de QUEM ESTÁ LOGADO na máquina (detectado abaixo), não no do admin.

  Registro de tudo o que foi feito: C:\ProgramData\PainelTI\painel.log
#>

#Requires -Version 5.1
$ErrorActionPreference = 'Continue'
$Host.UI.RawUI.WindowTitle = 'Painel de Suporte TI'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

# ---------- Base ----------

# Ajuste aqui o endereço do SharePoint da sua empresa (usado no teste de conexão).
$SharePointEmpresa = 'suaempresa.sharepoint.com'

$PastaTI = Join-Path $env:ProgramData 'PainelTI'
$Log = Join-Path $PastaTI 'painel.log'
New-Item -ItemType Directory -Path $PastaTI -Force | Out-Null

function Escrever-Log([string]$texto) {
    $linha = '{0:yyyy-MM-dd HH:mm:ss} | {1} | {2} | {3}' -f (Get-Date), $env:COMPUTERNAME, $env:USERNAME, $texto
    Add-Content -Path $Log -Value $linha -Encoding UTF8
}

function Eh-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Titulo([string]$texto) { Write-Host ''; Write-Host "=== $texto ===" -ForegroundColor Cyan }
function Ok([string]$texto) { Write-Host "[OK] $texto" -ForegroundColor Green }
function Aviso([string]$texto) { Write-Host "[!]  $texto" -ForegroundColor Yellow }
function Erro([string]$texto) { Write-Host "[X]  $texto" -ForegroundColor Red }

function Confirmar([string]$pergunta) {
    $r = Read-Host "$pergunta (S/N)"
    return $r -match '^[sS]'
}

function Pausar { Write-Host ''; Read-Host 'Enter para voltar ao menu' | Out-Null }

# Usuário logado na máquina (não o admin que abriu o painel) e a pasta do perfil dele.
function Obter-UsuarioLogado {
    $nome = (Get-CimInstance Win32_ComputerSystem).UserName
    if (-not $nome) { return $null }
    try {
        $sid = (New-Object Security.Principal.NTAccount $nome).Translate([Security.Principal.SecurityIdentifier]).Value
        $perfil = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$sid" -ErrorAction Stop).ProfileImagePath
        return [pscustomobject]@{ Nome = $nome; Sid = $sid; Perfil = $perfil }
    } catch {
        return [pscustomobject]@{ Nome = $nome; Sid = $null; Perfil = $null }
    }
}

function Tamanho-Pasta([string]$caminho) {
    if (-not (Test-Path $caminho)) { return 0 }
    (Get-ChildItem $caminho -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
}

function Limpar-Pasta([string]$caminho, [int]$diasMinimos = 1) {
    if (-not (Test-Path $caminho)) { return 0 }
    $antes = Tamanho-Pasta $caminho
    $limite = (Get-Date).AddDays(-$diasMinimos)
    Get-ChildItem $caminho -Recurse -Force -File -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -lt $limite } |
        Remove-Item -Force -ErrorAction SilentlyContinue
    Get-ChildItem $caminho -Recurse -Force -Directory -ErrorAction SilentlyContinue |
        Sort-Object { $_.FullName.Length } -Descending |
        Where-Object { -not (Get-ChildItem $_.FullName -Force -ErrorAction SilentlyContinue) } |
        Remove-Item -Force -ErrorAction SilentlyContinue
    return [math]::Max(0, $antes - (Tamanho-Pasta $caminho))
}

function MB([double]$bytes) { '{0:N0} MB' -f ($bytes / 1MB) }

# ---------- Manutenção ----------

function Limpar-Temporarios {
    Titulo 'Limpeza de arquivos temporários'
    $usuario = Obter-UsuarioLogado
    $pastas = @("$env:windir\Temp")
    if ($usuario -and $usuario.Perfil) {
        $pastas += Join-Path $usuario.Perfil 'AppData\Local\Temp'
        Write-Host "Usuário logado: $($usuario.Nome)"
    } else {
        Aviso 'Nenhum usuário logado encontrado; limpando só a pasta Temp do Windows.'
    }
    $total = 0
    foreach ($p in $pastas) {
        $liberado = Limpar-Pasta $p 1
        $total += $liberado
        Write-Host ("  {0}: {1} liberados" -f $p, (MB $liberado))
    }
    Ok "Total liberado: $(MB $total) (arquivos em uso ou com menos de 1 dia foram mantidos)."
    Escrever-Log "Limpeza de temporários: $(MB $total)"
}

# Apaga os arquivos que batem com o filtro, também nas subpastas (como o "del /f /s /q").
# Devolve quantos bytes foram de fato apagados; arquivos em uso são ignorados.
function Remover-Arquivos([string]$pasta, [string]$filtro = '*') {
    if (-not (Test-Path -LiteralPath $pasta)) { return 0 }
    $liberado = 0
    foreach ($f in Get-ChildItem -LiteralPath $pasta -Recurse -Force -File -Filter $filtro -ErrorAction SilentlyContinue) {
        try { $tam = $f.Length; Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop; $liberado += $tam } catch {}
    }
    return $liberado
}

# Limpeza Temporários 3.0: sistema + todos os perfis de usuário + navegadores e aplicativos.
function Limpeza-Temporarios3 {
    Titulo 'Limpeza Temporários 3.0'
    Aviso 'Vai FECHAR Edge, Chrome, Firefox, Vivaldi, Brave e OneDrive, esvaziar a Lixeira e DESATIVAR a hibernação.'
    Write-Host 'Limpa o Windows e TODOS os perfis de usuário deste PC. Salve o que estiver aberto nos navegadores.'
    if (-not (Confirmar 'Continuar?')) { Aviso 'Operação cancelada.'; return }
    $total = 0

    # --- Etapa 1: sistema ---
    Write-Host ''
    Write-Host '[+] Limpando Lixeira, temporários do Windows e desativando a hibernação...' -ForegroundColor DarkCyan
    powercfg.exe /hibernate off
    Clear-RecycleBin -Force -ErrorAction SilentlyContinue
    $win = "$env:SystemDrive\Windows"
    $total += Remover-Arquivos "$win\Temp"
    $total += Remover-Arquivos "$win\Logs\CBS" '*.log'
    $total += Remover-Arquivos "$win\Panther" '*.log'
    $total += Remover-Arquivos "$win\SoftwareDistribution" '*.log'
    if (Test-Path "$win\setupact.log") { $total += (Get-Item "$win\setupact.log").Length; Remove-Item "$win\setupact.log" -Force -ErrorAction SilentlyContinue }
    Write-Host '    - Limpando cache do Prefetch...'
    $total += Remover-Arquivos "$env:SystemRoot\Prefetch"
    $total += Remover-Arquivos "$env:ProgramData\VMware\logs" '*.log'
    $total += Remover-Arquivos "$env:ProgramFiles\Google\Chrome\Application\SetupMetrics" '*.pma'
    $total += Remover-Arquivos "$env:ProgramFiles\BraveSoftware\Brave-Browser\Application\SetupMetrics" '*.pma'
    Write-Host ("    Sistema: {0} liberados" -f (MB $total))

    # --- Etapa 2: perfis de usuário ---
    Write-Host ''
    Write-Host '[+] Limpando temporários de TODOS os perfis de usuário...' -ForegroundColor DarkCyan
    # Fecha os programas uma vez só, para os arquivos não ficarem bloqueados.
    Get-Process msedge, chrome, firefox, vivaldi, brave, OneDrive -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2

    $cachesNavegador = 'Cache\Cache_Data', 'Code Cache\js', 'Code Cache\wasm', 'GPUCache',
        'Service Worker\CacheStorage', 'Service Worker\Database', 'Service Worker\ScriptCache'
    $navegadores = 'AppData\Local\Microsoft\Edge\User Data', 'AppData\Local\Google\Chrome\User Data',
        'AppData\Local\Vivaldi\User Data', 'AppData\Local\BraveSoftware\Brave-Browser\User Data'

    foreach ($u in Get-ChildItem "$env:SystemDrive\Users" -Directory -Force -ErrorAction SilentlyContinue) {
        $p = $u.FullName
        if (-not (Test-Path "$p\AppData\Local")) { continue }
        $antes = $total

        # Temp, logs e dumps
        $total += Remover-Arquivos "$p\AppData\Local\Temp"
        $total += Remover-Arquivos "$p\AppData\Local\CrashDumps" '*.dmp'
        $total += Remover-Arquivos "$p\AppData\Local\Microsoft" '*.log'
        $total += Remover-Arquivos "$p\AppData\Local\Microsoft\Windows\Explorer" '*.db'
        $total += Remover-Arquivos "$p\AppData\Local\Microsoft\Windows\WebCache" '*.log'

        # Aplicativos: Adobe, Spotify, OneDrive, TeamViewer
        $total += Remover-Arquivos "$p\AppData\Roaming\Adobe\Common\Media Cache files"
        $total += Remover-Arquivos "$p\AppData\Roaming\Adobe" '*.log'
        $total += Remover-Arquivos "$p\AppData\Local\Spotify\Data"
        $total += Remover-Arquivos "$p\AppData\Local\Spotify\Browser\Cache\Cache_Data"
        $total += Remover-Arquivos "$p\AppData\Local\Spotify\Browser\GPUCache"
        $total += Remover-Arquivos "$p\AppData\Local\Microsoft\OneDrive" '*.odl'
        $total += Remover-Arquivos "$p\AppData\Local\Microsoft\OneDrive\setup\logs" '*.log'
        $total += Remover-Arquivos "$p\AppData\Local\TeamViewer\EdgeBrowserControl\Persistent"

        # Navegadores baseados em Chromium: todos os perfis (Default, Guest Profile, Profile N)
        foreach ($n in $navegadores) {
            $dados = Join-Path $p $n
            if (-not (Test-Path -LiteralPath $dados)) { continue }
            $perfis = Get-ChildItem -LiteralPath $dados -Directory -Force -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -eq 'Default' -or $_.Name -eq 'Guest Profile' -or $_.Name -like 'Profile *' }
            foreach ($perfil in $perfis) {
                foreach ($c in $cachesNavegador) { $total += Remover-Arquivos (Join-Path $perfil.FullName $c) }
            }
        }

        # Firefox
        foreach ($perfil in Get-ChildItem "$p\AppData\Local\Mozilla\Firefox\Profiles" -Directory -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -like '*.default-release' -or $_.Name -like '*.default' }) {
            $total += Remover-Arquivos (Join-Path $perfil.FullName 'cache2\entries')
        }

        Write-Host ("    - {0}: {1} liberados" -f $u.Name, (MB ($total - $antes)))
    }

    Write-Host ''
    Ok "Limpeza concluída! Total liberado: $(MB $total) (arquivos em uso foram mantidos)."
    Escrever-Log "Limpeza Temporários 3.0: $(MB $total)"
}

function Reparar-ArquivosWindows {
    Titulo 'Verificação e reparo de arquivos do Windows (SFC)'
    Aviso 'Pode levar de 10 a 20 minutos. Não feche esta janela.'
    sfc /scannow
    Escrever-Log 'SFC /scannow executado'
}

function Reparar-ImagemWindows {
    Titulo 'Reparo da imagem do Windows (DISM)'
    Aviso 'Precisa de internet e pode levar de 15 a 30 minutos. Depois, rode o SFC de novo.'
    DISM /Online /Cleanup-Image /RestoreHealth
    Escrever-Log 'DISM RestoreHealth executado'
}

function Verificar-Disco {
    Titulo 'Verificação do disco C: (somente leitura)'
    chkdsk C: /scan
    Escrever-Log 'chkdsk C: /scan executado'
}

function Saude-Disco {
    Titulo 'Saúde do disco (HD/SSD)'
    Get-PhysicalDisk | ForEach-Object {
        $c = $_ | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
        [pscustomobject]@{
            Disco       = $_.FriendlyName
            Tipo        = $_.MediaType
            Tamanho     = '{0:N0} GB' -f ($_.Size / 1GB)
            Saude       = $_.HealthStatus
            Situacao    = $_.OperationalStatus
            Temperatura = if ($c.Temperature) { "$($c.Temperature) °C" } else { '-' }
            Desgaste    = if ($null -ne $c.Wear) { "$($c.Wear)%" } else { '-' }
            ErrosLeitura = $c.ReadErrorsTotal
        }
    } | Format-List
    Get-Volume | Where-Object DriveLetter | Select-Object DriveLetter, FileSystemLabel,
        @{n = 'Livre'; e = { '{0:N1} GB' -f ($_.SizeRemaining / 1GB) } },
        @{n = 'Total'; e = { '{0:N1} GB' -f ($_.Size / 1GB) } } | Format-Table -AutoSize
    Aviso 'Se Saude não for "Healthy" ou o desgaste estiver alto, programe a troca do disco.'
    Escrever-Log 'Consultou a saúde do disco'
}

# ---------- Rede ----------

function Reset-Rede {
    Titulo 'Reset de rede (IP, Winsock e DNS)'
    Aviso 'O PC perde a rede por alguns segundos e precisa REINICIAR no final.'
    if (-not (Confirmar 'Continuar?')) { return }
    ipconfig /release | Out-Null
    ipconfig /flushdns
    netsh winsock reset
    netsh int ip reset | Out-Null
    ipconfig /renew | Out-Null
    Ok 'Rede redefinida. Reinicie o computador para concluir.'
    Escrever-Log 'Reset de rede'
}

function Info-Rede {
    Titulo 'Informações de rede'
    Get-NetIPConfiguration | Where-Object { $_.NetAdapter.Status -eq 'Up' } | ForEach-Object {
        [pscustomobject]@{
            Placa   = $_.InterfaceAlias
            IP      = ($_.IPv4Address.IPAddress -join ', ')
            Gateway = ($_.IPv4DefaultGateway.NextHop -join ', ')
            DNS     = ($_.DNSServer | Where-Object AddressFamily -eq 2).ServerAddresses -join ', '
        }
    } | Format-List
    $wifi = netsh wlan show interfaces 2>$null | Select-String 'SSID|Sinal|Signal' | Select-Object -First 3
    if ($wifi) { Write-Host 'Wi-Fi:'; $wifi | ForEach-Object { Write-Host "  $($_.Line.Trim())" } }
    Escrever-Log 'Consultou informações de rede'
    Write-Host ''
    if (Confirmar 'Ver a configuração completa (ipconfig /all)?') { ipconfig /all }
}

# Gateway da rota padrão preferida pelo Windows (ignora VPNs/placas virtuais com gateway 0.0.0.0).
function Obter-Gateway {
    Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
        Where-Object { $_.NextHop -ne '0.0.0.0' } |
        Sort-Object { $_.RouteMetric + (Get-NetIPInterface -InterfaceIndex $_.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue).InterfaceMetric } |
        Select-Object -First 1 -ExpandProperty NextHop
}

function Cor-Latencia([double]$ms) { if ($ms -ge 150) { 'Red' } elseif ($ms -ge 80) { 'Yellow' } else { 'Green' } }

# Ping um a um, mostrando a latência colorida, a perda e a média.
function Testar-Ping([string]$alvo, [string]$nome, [int]$vezes = 10) {
    Write-Host ''
    Write-Host "--- Ping: $nome ($alvo) ---" -ForegroundColor DarkCyan
    $tempos = @(); $perdidos = 0
    for ($i = 1; $i -le $vezes; $i++) {
        try {
            $r = Test-Connection -ComputerName $alvo -Count 1 -ErrorAction Stop
            $ms = [double]$r.ResponseTime; $tempos += $ms
            Write-Host ('  {0,2}/{1}  {2} ms' -f $i, $vezes, $ms) -ForegroundColor (Cor-Latencia $ms)
        } catch { $perdidos++; Write-Host ('  {0,2}/{1}  SEM RESPOSTA' -f $i, $vezes) -ForegroundColor Red }
    }
    $perda = [math]::Round($perdidos * 100 / $vezes, 1)
    $media = if ($tempos.Count) { [math]::Round(($tempos | Measure-Object -Average).Average, 1) } else { $null }
    $texto = "Perda: $perda%" + $(if ($null -ne $media) { " | Média: $media ms" } else { '' })
    if ($perdidos -eq $vezes) { Erro "$nome não respondeu. $texto" }
    elseif ($perdidos -gt 0 -or $media -ge 80) { Aviso "$nome instável. $texto" }
    else { Ok "$nome. $texto" }
    return [pscustomobject]@{ Ok = ($perdidos -lt $vezes); Perda = $perda; Media = $media }
}

function Testar-Porta([string]$alvo, [int]$porta = 443, [int]$msLimite = 5000) {
    $cliente = New-Object Net.Sockets.TcpClient
    try {
        $tentativa = $cliente.BeginConnect($alvo, $porta, $null, $null)
        if ($tentativa.AsyncWaitHandle.WaitOne($msLimite, $false)) { $cliente.EndConnect($tentativa); return $true }
        return $false
    } catch { return $false } finally { $cliente.Close() }
}

function Diagnostico-Completo {
    Titulo 'Diagnóstico completo da rede'
    Write-Host 'Leva cerca de 1 minuto. Verde: até 79 ms | Amarelo: 80-149 ms | Vermelho: 150 ms ou mais.' -ForegroundColor DarkGray

    $gateway = Obter-Gateway
    if ($gateway) { $roteador = Testar-Ping $gateway 'Roteador (gateway)' 4 }
    else { Erro 'Sem gateway: cabo ou Wi-Fi desconectado?'; $roteador = [pscustomobject]@{ Ok = $false } }
    $net1 = Testar-Ping '1.1.1.1' 'Internet (Cloudflare)' 10
    $net2 = Testar-Ping '8.8.8.8' 'Internet (Google)' 10

    Write-Host ''
    Write-Host '--- DNS e serviços (HTTPS, porta 443) ---' -ForegroundColor DarkCyan
    try { Resolve-DnsName 'www.microsoft.com' -ErrorAction Stop | Out-Null; $dns = $true; Ok 'Resolução de DNS (www.microsoft.com)' }
    catch { $dns = $false; Erro 'Resolução de DNS falhou' }
    $servicos = [ordered]@{
        'Microsoft (www.microsoft.com)' = 'www.microsoft.com'
        'Microsoft 365 / Outlook'       = 'outlook.office365.com'
        'Teams'                         = 'teams.microsoft.com'
        'SharePoint da empresa'         = $SharePointEmpresa
    }
    $falhasServico = 0
    foreach ($s in $servicos.Keys) {
        if (Testar-Porta $servicos[$s]) { Ok $s } else { $falhasServico++; Erro "$s não respondeu" }
    }

    Write-Host ''
    Write-Host '--- Rota até 1.1.1.1 ---' -ForegroundColor DarkCyan
    tracert -d -w 700 -h 12 1.1.1.1

    Write-Host ''
    Write-Host '--- Conclusão ---' -ForegroundColor DarkCyan
    if (-not $roteador.Ok) { Erro 'O roteador não responde: problema no cabo, Wi-Fi ou na placa de rede deste PC.' }
    elseif (-not ($net1.Ok -or $net2.Ok)) { Erro 'Roteador ok, mas sem internet: link da operadora ou firewall.' }
    elseif (-not $dns) { Erro 'Internet ok, mas o DNS falha: tente "Limpar cache de DNS" ou verifique o DNS configurado.' }
    elseif ($falhasServico) { Aviso 'Internet ok, mas algum serviço não respondeu: firewall/proxy ou instabilidade do serviço.' }
    elseif ($net1.Perda -gt 0 -or $net2.Perda -gt 0 -or $net1.Media -ge 80 -or $net2.Media -ge 80) { Aviso 'Conexão funcionando, mas com perda ou lentidão. Use o ping em tempo real para acompanhar.' }
    else { Ok 'Rede funcionando normalmente.' }
    Escrever-Log ("Diagnóstico de rede: gateway {0}, perda {1}%/{2}%, DNS {3}, serviços com falha {4}" -f $(if ($roteador.Ok) { 'ok' } else { 'falhou' }), $net1.Perda, $net2.Perda, $(if ($dns) { 'ok' } else { 'falhou' }), $falhasServico)
}

function Ping-TempoReal {
    Titulo 'Ping em tempo real (1.1.1.1)'
    Aviso 'Pressione Q para parar.'
    Write-Host 'Verde: até 79 ms | Amarelo: 80-149 ms | Vermelho: 150 ms ou mais.' -ForegroundColor DarkGray
    $total = 0; $perdidos = 0
    while ($true) {
        $total++
        $hora = Get-Date -Format 'HH:mm:ss'
        try {
            $r = Test-Connection '1.1.1.1' -Count 1 -ErrorAction Stop
            $ms = [double]$r.ResponseTime
            Write-Host "  $hora  $ms ms" -ForegroundColor (Cor-Latencia $ms)
        } catch { $perdidos++; Write-Host "  $hora  SEM RESPOSTA" -ForegroundColor Red }
        for ($j = 0; $j -lt 10; $j++) {
            Start-Sleep -Milliseconds 100
            if ([Console]::KeyAvailable -and [Console]::ReadKey($true).Key -eq 'Q') {
                Write-Host ''
                Write-Host ("Enviados: {0} | Perdidos: {1} ({2:N1}%)" -f $total, $perdidos, (100 * $perdidos / $total))
                Escrever-Log "Ping em tempo real: $total enviados, $perdidos perdidos"
                return
            }
        }
    }
}

function Teste-Velocidade {
    Titulo 'Teste de velocidade da internet'
    Start-Process 'https://www.speedtest.net/'
    Ok 'Speedtest aberto no navegador padrão. Clique em "GO".'
    Escrever-Log 'Abriu o teste de velocidade (speedtest.net)'
}

function Limpar-DNS {
    Titulo 'Limpar cache de DNS'
    ipconfig /flushdns
    Escrever-Log 'Flush DNS'
}

function Abrir-ConexoesRede { Start-Process ncpa.cpl; Ok 'Conexões de Rede aberto.'; Escrever-Log 'Abriu Conexões de Rede' }

# Submenu que reúne todas as ferramentas de rede.
function Menu-Rede {
    $itens = [ordered]@{
        '1' = @('Diagnóstico completo (roteador, internet, DNS, Microsoft 365, rota)', ${function:Diagnostico-Completo})
        '2' = @('Ping em tempo real', ${function:Ping-TempoReal})
        '3' = @('Informações de rede (IP, gateway, DNS, Wi-Fi)', ${function:Info-Rede})
        '4' = @('Teste de velocidade (Speedtest.net)', ${function:Teste-Velocidade})
        '5' = @('Limpar cache de DNS', ${function:Limpar-DNS})
        '6' = @('Abrir Conexões de Rede', ${function:Abrir-ConexoesRede})
        '7' = @('Reset de rede (IP, Winsock e DNS) - exige reiniciar', ${function:Reset-Rede})
    }
    while ($true) {
        Clear-Host
        Write-Host '============================================================' -ForegroundColor DarkCyan
        Write-Host '            FERRAMENTA DE DIAGNÓSTICO DE REDE' -ForegroundColor Cyan
        Write-Host '============================================================' -ForegroundColor DarkCyan
        Write-Host ' Legenda: ' -NoNewline
        Write-Host '[OK] funcionando  ' -ForegroundColor Green -NoNewline
        Write-Host '[!] atenção  ' -ForegroundColor Yellow -NoNewline
        Write-Host '[X] falha' -ForegroundColor Red
        Write-Host ''
        foreach ($k in $itens.Keys) { Write-Host (' [{0}] {1}' -f $k, $itens[$k][0]) }
        Write-Host ''
        Write-Host ' [0] Voltar ao menu principal'
        Write-Host ''
        $op = (Read-Host 'Escolha uma opção').Trim()
        if ($op -eq '0' -or $op -eq '') { return }
        if ($itens.Contains($op)) {
            try { & $itens[$op][1] }
            catch { Erro $_.Exception.Message; Escrever-Log "ERRO na ferramenta de rede, opção ${op}: $($_.Exception.Message)" }
            Write-Host ''; Read-Host 'Enter para voltar à ferramenta de rede' | Out-Null
        } else { Aviso 'Opção inválida.'; Start-Sleep -Seconds 1 }
    }
}

function Reconectar-Athena {
    Titulo 'Reconectar Athena'
    Write-Host 'Verificando acesso ao servidor ATHENA...'
    if (-not (Test-Connection -ComputerName 'athena' -Count 1 -Quiet -ErrorAction SilentlyContinue)) {
        Erro 'Não foi possível localizar o servidor ATHENA.'
        Aviso 'Verifique se a VPN está conectada.'
        Escrever-Log 'Reconectar Athena: servidor indisponível'
        return
    }

    Ok 'Servidor ATHENA encontrado.'
    Write-Host 'Reconectando unidade I: ...'
    & net.exe use 'I:' /delete /y 2>$null | Out-Null
    & net.exe use 'I:' '\\athena\Users' '/persistent:yes'
    $codigoSaida = $LASTEXITCODE
    if ($codigoSaida -ne 0) {
        Erro 'Falha ao mapear a unidade I:.'
        Aviso 'Verifique suas permissões ou a conexão VPN.'
        Escrever-Log "Reconectar Athena: falha ao mapear unidade I: (código $codigoSaida)"
        return
    }

    Ok 'Unidade I: mapeada com sucesso.'
    Start-Process explorer.exe -ArgumentList 'I:\'
    Escrever-Log 'Reconectou unidade I: para \\athena\Users'
}

# ---------- Impressão ----------

function Limpar-FilaImpressao {
    Titulo 'Limpar fila de impressão travada'
    Stop-Service Spooler -Force
    Remove-Item "$env:windir\System32\spool\PRINTERS\*" -Force -ErrorAction SilentlyContinue
    Start-Service Spooler
    if ((Get-Service Spooler).Status -eq 'Running') { Ok 'Fila limpa e serviço de impressão reiniciado.' }
    else { Erro 'O serviço de impressão não voltou. Verifique em services.msc.' }
    Escrever-Log 'Limpou a fila de impressão'
}

function Limpar-CacheCupom {
    Titulo 'Limpeza de cache das impressoras de cupom'
    Aviso 'Cancela trabalhos pendentes de TODAS as impressoras deste PC.'
    Write-Host 'Não remove drivers, portas ou configurações.'
    Write-Host ''
    if (-not (Confirmar 'Deseja continuar?')) { Aviso 'Operação cancelada pelo usuário.'; return }

    Write-Host ''
    Write-Host 'Parando serviço Spooler...'
    Stop-Service Spooler -Force -ErrorAction SilentlyContinue
    try { (Get-Service Spooler).WaitForStatus('Stopped', [TimeSpan]::FromSeconds(20)) } catch {}
    if ((Get-Service Spooler).Status -ne 'Stopped') {
        Erro 'Spooler não parou. Nenhum arquivo removido.'
        Escrever-Log 'Limpeza de cache de cupom: Spooler não parou'
        return
    }

    $spool = "$env:SystemRoot\System32\spool\PRINTERS"
    Write-Host 'Removendo arquivos temporários da fila...'
    Remove-Item "$spool\*.SPL", "$spool\*.SHD" -Force -ErrorAction SilentlyContinue
    $restantes = @(Get-ChildItem "$spool\*.SPL", "$spool\*.SHD" -ErrorAction SilentlyContinue).Count

    Write-Host 'Iniciando serviço Spooler...'
    Start-Service Spooler -ErrorAction SilentlyContinue
    try { (Get-Service Spooler).WaitForStatus('Running', [TimeSpan]::FromSeconds(20)) } catch {}
    if ((Get-Service Spooler).Status -ne 'Running') {
        Erro 'Spooler não iniciou. Verifique o serviço em services.msc.'
        Escrever-Log 'Limpeza de cache de cupom: Spooler não iniciou'
        return
    }

    Write-Host ''
    if ($restantes -gt 0) {
        Aviso "Concluído com avisos: $restantes arquivo(s) não foram removidos."
        Escrever-Log "Limpeza de cache de cupom com avisos ($restantes arquivos restantes)"
    } else {
        Ok 'Limpeza realizada com sucesso! Fila de impressão limpa.'
        Escrever-Log 'Limpeza de cache das impressoras de cupom'
    }
    Write-Host 'Teste uma nova impressão de cupom.'
}

function Listar-Impressoras {
    Titulo 'Impressoras instaladas'
    Get-Printer | Select-Object Name, PrinterStatus, PortName, Default | Format-Table -AutoSize
    Escrever-Log 'Listou impressoras'
}

function Testar-Impressora {
    Titulo 'Localizar e testar impressora por setor'
    $termo = (Read-Host 'Digite o nome ou setor da impressora').Trim()
    if (-not $termo) {
        Aviso 'Digite o nome ou setor para localizar uma impressora.'
        return
    }

    $impressoras = @(Get-Printer -ErrorAction Stop | Where-Object {
        $_.Name.IndexOf($termo, [System.StringComparison]::OrdinalIgnoreCase) -ge 0
    })
    if ($impressoras.Count -eq 0) {
        Aviso "Nenhuma impressora instalada corresponde a '$termo'."
        Escrever-Log "Teste impressora: nenhuma correspondência para '$termo'"
        return
    }

    if ($impressoras.Count -gt 1) {
        Write-Host 'Mais de uma impressora corresponde à busca:'
        for ($i = 0; $i -lt $impressoras.Count; $i++) {
            Write-Host (' [{0}] {1}' -f ($i + 1), $impressoras[$i].Name)
        }
        $selecao = (Read-Host 'Digite o número da impressora').Trim()
        $indice = 0
        if (-not [int]::TryParse($selecao, [ref]$indice) -or $indice -lt 1 -or $indice -gt $impressoras.Count) {
            Aviso 'Seleção inválida. Execute a busca novamente e escolha um número da lista.'
            return
        }
        $impressora = $impressoras[$indice - 1]
    } else {
        $impressora = $impressoras[0]
    }

    $porta = Get-PrinterPort -Name $impressora.PortName -ErrorAction Stop
    $endereco = $porta.PrinterHostAddress
    if (-not $endereco -and $impressora.PortName -match '^(?:IP_)?(?<Address>(?:\d{1,3}\.){3}\d{1,3})$') {
        $endereco = $Matches.Address
    }
    if (-not $endereco) {
        Erro "A porta '$($impressora.PortName)' não informa o IP da impressora."
        Aviso 'Impressoras compartilhadas ou WSD podem não expor o IP neste computador.'
        Escrever-Log "Teste impressora: IP não disponível para $($impressora.Name)"
        return
    }

    try {
        $enderecos = [System.Net.Dns]::GetHostAddresses($endereco)
        $ip = $enderecos | Where-Object {
            $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork
        } | Select-Object -First 1
        if (-not $ip) { $ip = $enderecos | Select-Object -First 1 }
    } catch {
        Erro "Não foi possível resolver o endereço '$endereco': $($_.Exception.Message)"
        Escrever-Log "Teste impressora: falha ao resolver $endereco ($($_.Exception.Message))"
        return
    }
    if (-not $ip) {
        Erro "Nenhum endereço IP foi encontrado para '$endereco'."
        Escrever-Log "Teste impressora: nenhum IP encontrado para $endereco"
        return
    }

    $ipTexto = $ip.IPAddressToString
    Write-Host "Impressora: $($impressora.Name)"
    Write-Host "IP: $ipTexto"

    $portaTeste = if ($porta.LprQueueName) { 515 } elseif ($porta.PortNumber -gt 0) { $porta.PortNumber } else { $null }
    if ($portaTeste) {
        $teste = Test-NetConnection -ComputerName $ipTexto -Port $portaTeste -InformationLevel Detailed -WarningAction SilentlyContinue
        $teste | Format-List ComputerName, RemoteAddress, RemotePort, InterfaceAlias, SourceAddress, TcpTestSucceeded
        if ($teste.TcpTestSucceeded) { Ok "Porta TCP $portaTeste acessível." }
        else { Erro "Não foi possível conectar à porta TCP $portaTeste." }
        $status = if ($teste.TcpTestSucceeded) { 'OK' } else { 'falhou' }
        Escrever-Log "Teste impressora: $($impressora.Name) | $ipTexto | TCP/$portaTeste $status"
    } else {
        $teste = Test-NetConnection -ComputerName $ipTexto -InformationLevel Detailed -WarningAction SilentlyContinue
        $teste | Format-List ComputerName, RemoteAddress, PingSucceeded
        if ($teste.PingSucceeded) { Ok 'Impressora respondeu ao teste de rede.' }
        else { Erro 'A impressora não respondeu ao teste de rede.' }
        $status = if ($teste.PingSucceeded) { 'OK' } else { 'falhou' }
        Escrever-Log "Teste impressora: $($impressora.Name) | $ipTexto | ping $status"
    }
}

# Script de instalação das impressoras no servidor (antigo "Impressoras Costão.bat").
$ScriptImpressoras = '\\ATHENA\Users\Drivers\Deploy\Projeto Selene.ps1'

function Instalar-Impressoras {
    Titulo 'Instalar impressoras'
    if (-not (Test-Path $ScriptImpressoras)) {
        Erro "Não consegui acessar $ScriptImpressoras"
        Aviso 'Confira se o PC está na rede e se a conta atual tem acesso ao ATHENA.'
        Escrever-Log 'Instalar impressoras: servidor ATHENA inacessível'
        return
    }
    $copia = Join-Path $env:TEMP 'Projeto Selene.ps1'
    try { Copy-Item $ScriptImpressoras $copia -Force -ErrorAction Stop }
    catch {
        Erro "Falha ao copiar o script do ATHENA: $($_.Exception.Message)"
        Escrever-Log "Instalar impressoras: falha ao copiar ($($_.Exception.Message))"
        return
    }
    # O painel já roda como admin, então a janela nova herda o admin sem pedir de novo.
    Write-Host 'Abrindo a instalação em outra janela. Aguarde ela terminar...' -ForegroundColor DarkGray
    $proc = Start-Process -FilePath 'powershell.exe' -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$copia`"" -Wait -PassThru
    if ($proc.ExitCode -eq 0) { Ok 'Instalação das impressoras finalizada.' }
    else { Aviso "A instalação terminou com código $($proc.ExitCode). Confira se as impressoras apareceram (opção 11)." }
    Escrever-Log "Instalou impressoras (Projeto Selene.ps1, código $($proc.ExitCode))"
}

# ---------- Sistema ----------

function Info-Sistema {
    Titulo 'Informações do sistema'
    $so = Get-CimInstance Win32_OperatingSystem
    $pc = Get-CimInstance Win32_ComputerSystem
    $bios = Get-CimInstance Win32_BIOS
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $c = Get-Volume -DriveLetter C
    $usuario = Obter-UsuarioLogado
    [pscustomobject]@{
        Computador     = $env:COMPUTERNAME
        UsuarioLogado  = if ($usuario) { $usuario.Nome } else { '-' }
        Fabricante     = "$($pc.Manufacturer) $($pc.Model)"
        NumeroSerie    = $bios.SerialNumber
        Windows        = "$($so.Caption) ($($so.Version))"
        Processador    = $cpu.Name.Trim()
        Memoria        = '{0:N0} GB' -f ($pc.TotalPhysicalMemory / 1GB)
        DiscoC         = '{0:N0} GB livres de {1:N0} GB' -f ($c.SizeRemaining / 1GB), ($c.Size / 1GB)
        LigadoDesde    = $so.LastBootUpTime
        DiasLigado     = [math]::Round(((Get-Date) - $so.LastBootUpTime).TotalDays, 1)
    } | Format-List
    if ((((Get-Date) - $so.LastBootUpTime).TotalDays) -gt 7) { Aviso 'Ligado há mais de 7 dias: peça para reiniciar.' }
    Escrever-Log 'Consultou informações do sistema'
}

function GB([double]$bytes) { '{0:N0} GB' -f ($bytes / 1GB) }

# Ficha completa da máquina: computador, processador, memória (pente a pente),
# discos, placa de vídeo, rede, monitores e bateria. Pode salvar em .txt.
function Especificacoes-Computador {
    Titulo 'Especificações completas do computador'
    Write-Host 'Coletando informações...'
    $linhas = New-Object System.Collections.Generic.List[string]
    function Sec([string]$t) { $linhas.Add(''); $linhas.Add("--- $t ---") }
    function Item([string]$rotulo, $valor) { $linhas.Add(('  {0,-22} {1}' -f $rotulo, $valor)) }

    $so = Get-CimInstance Win32_OperatingSystem
    $pc = Get-CimInstance Win32_ComputerSystem
    $bios = Get-CimInstance Win32_BIOS
    $placa = Get-CimInstance Win32_BaseBoard
    $chassi = (Get-CimInstance Win32_SystemEnclosure).ChassisTypes
    $notebook = [bool]($chassi | Where-Object { $_ -in 8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32 })
    $usuario = Obter-UsuarioLogado
    $versao = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue).DisplayVersion

    Sec 'COMPUTADOR'
    Item 'Nome' $env:COMPUTERNAME
    Item 'Usuário logado' $(if ($usuario) { $usuario.Nome } else { '-' })
    Item 'Tipo' $(if ($notebook) { 'Notebook' } else { 'Desktop' })
    Item 'Fabricante/Modelo' "$($pc.Manufacturer) $($pc.Model)"
    Item 'Número de série' $bios.SerialNumber
    Item 'Placa-mãe' "$($placa.Manufacturer) $($placa.Product)"
    Item 'BIOS' "$($bios.SMBIOSBIOSVersion) ($('{0:dd/MM/yyyy}' -f $bios.ReleaseDate))"
    Item 'Windows' "$($so.Caption) $versao (build $($so.BuildNumber))"
    Item 'Instalado em' ('{0:dd/MM/yyyy}' -f $so.InstallDate)
    Item 'Ligado desde' ('{0:dd/MM/yyyy HH:mm}' -f $so.LastBootUpTime)

    Sec 'PROCESSADOR'
    foreach ($cpu in Get-CimInstance Win32_Processor) {
        Item 'Modelo' $cpu.Name.Trim()
        Item 'Núcleos / threads' "$($cpu.NumberOfCores) núcleos / $($cpu.NumberOfLogicalProcessors) threads"
        Item 'Velocidade máxima' ('{0:N2} GHz' -f ($cpu.MaxClockSpeed / 1000))
        Item 'Uso agora' "$($cpu.LoadPercentage)%"
    }

    Sec 'MEMÓRIA RAM'
    $pentes = @(Get-CimInstance Win32_PhysicalMemory)
    $slots = (Get-CimInstance Win32_PhysicalMemoryArray | Measure-Object MemoryDevices -Sum).Sum
    $tipos = @{ 20 = 'DDR'; 21 = 'DDR2'; 24 = 'DDR3'; 26 = 'DDR4'; 30 = 'LPDDR4'; 34 = 'DDR5'; 35 = 'LPDDR5' }
    $livre = $so.FreePhysicalMemory * 1KB
    Item 'Total' (GB $pc.TotalPhysicalMemory)
    Item 'Em uso agora' ('{0} de {1} ({2:N0}%)' -f (GB ($pc.TotalPhysicalMemory - $livre)), (GB $pc.TotalPhysicalMemory), (100 * ($pc.TotalPhysicalMemory - $livre) / $pc.TotalPhysicalMemory))
    Item 'Slots usados' $(if ($slots) { "$($pentes.Count) de $slots" } else { "$($pentes.Count)" })
    $i = 0
    foreach ($p in $pentes) {
        $i++
        $tipo = if ($tipos.ContainsKey([int]$p.SMBIOSMemoryType)) { $tipos[[int]$p.SMBIOSMemoryType] } else { 'tipo ?' }
        $velocidade = if ($p.ConfiguredClockSpeed) { $p.ConfiguredClockSpeed } else { $p.Speed }
        Item "Pente $i" ('{0} {1} {2} MHz - {3} {4} ({5})' -f (GB $p.Capacity), $tipo, $velocidade, $p.Manufacturer, "$($p.PartNumber)".Trim(), $p.DeviceLocator)
    }

    Sec 'ARMAZENAMENTO'
    $saudes = @{ 'Healthy' = 'boa'; 'Warning' = 'ATENÇÃO'; 'Unhealthy' = 'RUIM' }
    foreach ($d in Get-PhysicalDisk -ErrorAction SilentlyContinue) {
        $saude = if ($saudes.ContainsKey("$($d.HealthStatus)")) { $saudes["$($d.HealthStatus)"] } else { "$($d.HealthStatus)" }
        Item 'Disco' ('{0} | {1} {2} | {3} | saúde: {4}' -f $d.FriendlyName, $d.MediaType, $d.BusType, (GB $d.Size), $saude)
        if ($saude -ne 'boa') { $linhas.Add('  [!] Disco com problema de saúde: faça backup e avalie a troca.') }
    }
    foreach ($v in Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter -and $_.DriveType -eq 'Fixed' -and $_.Size -gt 0 }) {
        $pct = 100 * [double]$v.SizeRemaining / [double]$v.Size
        Item "Unidade $($v.DriveLetter):" ('{0} livres de {1} ({2:N0}% livre)' -f (GB $v.SizeRemaining), (GB $v.Size), $pct)
        if ($pct -lt 10) { $linhas.Add("  [!] Pouco espaço livre em $($v.DriveLetter): (menos de 10%).") }
    }

    Sec 'PLACA DE VÍDEO'
    foreach ($g in Get-CimInstance Win32_VideoController) {
        Item 'Modelo' $g.Name
        Item 'Driver' "$($g.DriverVersion) ($('{0:dd/MM/yyyy}' -f $g.DriverDate))"
        if ($g.CurrentHorizontalResolution) { Item 'Resolução' "$($g.CurrentHorizontalResolution) x $($g.CurrentVerticalResolution)" }
    }

    Sec 'MONITORES'
    try {
        $monitores = Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID -ErrorAction Stop
        foreach ($m in $monitores) {
            $nome = -join ($m.UserFriendlyName | Where-Object { $_ } | ForEach-Object { [char]$_ })
            $fab = -join ($m.ManufacturerName | Where-Object { $_ } | ForEach-Object { [char]$_ })
            Item 'Monitor' $(if ($nome) { "$fab $nome" } else { "$fab (tela integrada)" })
        }
    } catch { Item 'Monitor' 'não foi possível ler' }

    Sec 'REDE'
    foreach ($a in Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Sort-Object Status -Descending) {
        if ($a.Status -eq 'Up') {
            $ip = (Get-NetIPAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | Select-Object -First 1).IPAddress
            Item $a.Name ('{0} | conectado, {1} | IP {2} | MAC {3}' -f $a.InterfaceDescription, $a.LinkSpeed, $ip, $a.MacAddress)
        } else {
            Item $a.Name ('{0} | desconectado | MAC {1}' -f $a.InterfaceDescription, $a.MacAddress)
        }
    }

    if ($notebook) {
        Sec 'BATERIA'
        $bat = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($bat) {
            Item 'Carga atual' "$($bat.EstimatedChargeRemaining)%"
            try {
                $projeto = (Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData -ErrorAction Stop | Select-Object -First 1).DesignedCapacity
                $atual = (Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity -ErrorAction Stop | Select-Object -First 1).FullChargedCapacity
                if ($projeto -and $atual) {
                    $saude = 100 * $atual / $projeto
                    Item 'Saúde da bateria' ('{0:N0}% da capacidade original' -f $saude)
                    if ($saude -lt 60) { $linhas.Add('  [!] Bateria bem desgastada: avaliar troca.') }
                }
            } catch { Item 'Saúde da bateria' 'não foi possível ler (o painel precisa estar como administrador)' }
        } else { Item 'Bateria' 'não encontrada' }
    }

    foreach ($l in $linhas) {
        if ($l -like '---*') { Write-Host $l -ForegroundColor DarkCyan } elseif ($l -like '  `[!`]*') { Write-Host $l -ForegroundColor Yellow } else { Write-Host $l }
    }
    Write-Host ''
    if (Confirmar 'Salvar esta ficha em arquivo .txt?') {
        $arquivo = Join-Path $PastaTI ("Ficha_{0}_{1:yyyy-MM-dd}.txt" -f $env:COMPUTERNAME, (Get-Date))
        $cab = @("FICHA DO COMPUTADOR", ("Gerada em {0:dd/MM/yyyy HH:mm}" -f (Get-Date)))
        ($cab + $linhas) | Set-Content -Path $arquivo -Encoding UTF8
        ($cab + $linhas) -join "`r`n" | Set-Clipboard -ErrorAction SilentlyContinue
        Ok "Ficha salva em $arquivo (e copiada para a área de transferência)."
        Start-Process explorer.exe -ArgumentList "/select,`"$arquivo`""
    }
    Escrever-Log 'Consultou as especificações completas do computador'
}

function Monitor-Recursos {
    Titulo 'Processos que mais usam memória'
    Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 10 Name,
        @{n = 'Memoria'; e = { MB $_.WorkingSet64 } } | Format-Table -AutoSize
    Start-Process resmon.exe
    Escrever-Log 'Abriu o Monitor de Recursos'
}

function Dispositivos-ComErro {
    Titulo 'Dispositivos com problema'
    $erros = Get-PnpDevice -PresentOnly | Where-Object { $_.Status -notin 'OK', 'Unknown' }
    if ($erros) {
        $erros | Group-Object Status, Class, FriendlyName | ForEach-Object {
            [pscustomobject]@{
                Status      = $_.Group[0].Status
                Tipo        = $_.Group[0].Class
                Dispositivo = $_.Group[0].FriendlyName
                Qtde        = $_.Count
            }
        } | Format-Table -AutoSize
        Write-Host 'Dica: "Degraded" em componentes de software (ex.: Intel XTU) costuma ser inofensivo.'
        if (Confirmar 'Procurar drivers novos no Windows Update?') { Atualizar-Drivers; return }
    } else { Ok 'Nenhum dispositivo com erro.' }
    if (Confirmar 'Abrir o Gerenciador de Dispositivos?') { Start-Process devmgmt.msc }
    Escrever-Log 'Verificou dispositivos com erro'
}

function Atualizar-Drivers {
    Titulo 'Atualizar drivers pelo Windows Update'
    Aviso 'A busca pode levar alguns minutos.'
    $sessao = New-Object -ComObject Microsoft.Update.Session
    $busca = $sessao.CreateUpdateSearcher()
    try { $resultado = $busca.Search("IsInstalled=0 and Type='Driver' and IsHidden=0") }
    catch { Erro "Não foi possível consultar o Windows Update: $($_.Exception.Message)"; return }
    if ($resultado.Updates.Count -eq 0) {
        Ok 'Nenhum driver novo disponível. Todos os drivers estão em dia pelo Windows Update.'
        Escrever-Log 'Drivers: nenhum disponível'
        return
    }
    $i = 0
    foreach ($u in $resultado.Updates) {
        $i++
        $data = if ($u.DriverVerDate) { '{0:dd/MM/yyyy}' -f $u.DriverVerDate } else { '-' }
        Write-Host (' {0,2}. {1}  [{2}, {3}]' -f $i, $u.Title, $u.DriverClass, $data)
    }
    Write-Host ''
    if (-not (Confirmar "Instalar os $i driver(s)?")) { return }
    $lista = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($u in $resultado.Updates) {
        if (-not $u.EulaAccepted) { $u.AcceptEula() }
        [void]$lista.Add($u)
    }
    Write-Host 'Baixando...'
    $baixar = $sessao.CreateUpdateDownloader(); $baixar.Updates = $lista; [void]$baixar.Download()
    Write-Host 'Instalando...'
    $instalar = $sessao.CreateUpdateInstaller(); $instalar.Updates = $lista
    $fim = $instalar.Install()
    $codigos = @{ 2 = 'instalado'; 3 = 'instalado com avisos'; 4 = 'falhou'; 5 = 'cancelado' }
    for ($n = 0; $n -lt $lista.Count; $n++) {
        $r = $fim.GetUpdateResult($n).ResultCode
        $texto = if ($codigos.ContainsKey([int]$r)) { $codigos[[int]$r] } else { "código $r" }
        Write-Host (' - {0}: {1}' -f $lista.Item($n).Title, $texto)
    }
    if ($fim.RebootRequired) { Aviso 'Reinicie o computador para concluir.' }
    Ok 'Atualização de drivers concluída.'
    Escrever-Log "Drivers: $i atualização(ões) instaladas (resultado $($fim.ResultCode))"
}

function Backup-Drivers {
    Titulo 'Backup dos drivers instalados'
    $destino = Join-Path $PastaTI ("Drivers_{0}_{1:yyyy-MM-dd}" -f $env:COMPUTERNAME, (Get-Date))
    New-Item -ItemType Directory -Path $destino -Force | Out-Null
    Export-WindowsDriver -Online -Destination $destino | Out-Null
    Ok "Drivers salvos em $destino"
    Escrever-Log "Backup de drivers em $destino"
}

function Atualizacoes-Windows {
    Titulo 'Windows Update'
    Start-Process 'ms-settings:windowsupdate'
    try { Start-Process UsoClient.exe -ArgumentList 'StartScan' -WindowStyle Hidden } catch {}
    Ok 'Procura de atualizações iniciada; a tela do Windows Update foi aberta.'
    Escrever-Log 'Iniciou o Windows Update'
}

# ---------- Microsoft 365 ----------

function Limpar-CacheTeams {
    Titulo 'Limpar cache do Teams'
    $usuario = Obter-UsuarioLogado
    if (-not ($usuario -and $usuario.Perfil)) { Erro 'Nenhum usuário logado encontrado.'; return }
    Aviso "O Teams de $($usuario.Nome) será fechado. Conversas e arquivos não são apagados."
    if (-not (Confirmar 'Continuar?')) { return }
    Get-Process ms-teams, Teams -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Seconds 2
    $caches = @(
        'AppData\Local\Packages\MSTeams_8wekyb3d8bbwe\LocalCache\Microsoft\MSTeams',
        'AppData\Roaming\Microsoft\Teams'
    ) | ForEach-Object { Join-Path $usuario.Perfil $_ }
    foreach ($c in $caches) {
        if (Test-Path $c) { Remove-Item "$c\*" -Recurse -Force -ErrorAction SilentlyContinue; Ok "Limpo: $c" }
    }
    Ok 'Peça para a pessoa abrir o Teams de novo.'
    Escrever-Log "Limpou o cache do Teams de $($usuario.Nome)"
}

function Instalar-PowerBI {
    Titulo 'Instalar Power BI Desktop'
    Write-Host 'Abrindo a página oficial de download do Power BI Desktop.'
    Start-Process 'https://www.microsoft.com/pt-br/download/details.aspx?id=58494'
    Ok 'Página de download aberta no navegador.'
    Escrever-Log 'Abriu a página oficial de download do Power BI Desktop'
}

# Pacote de instalação do Office no servidor (setup.exe + XML de configuração, ou um instalador .exe).
$PastaOffice365 = '\\kratos\RepositorioTI\Documentação TIC\Instalação Pacotes Office\Office 365'

function Instalar-Office365 {
    Titulo 'Instalar Microsoft 365'
    if (-not (Test-Path -LiteralPath $PastaOffice365)) {
        Erro "Não consegui acessar $PastaOffice365"
        Aviso 'Confira se o PC está na rede/VPN e se a conta atual tem acesso ao KRATOS.'
        Escrever-Log 'Instalar Microsoft 365: servidor KRATOS inacessível'
        return
    }

    $arquivos = Get-ChildItem -LiteralPath $PastaOffice365 -File
    $setup = $arquivos | Where-Object Name -eq 'setup.exe' | Select-Object -First 1
    $xmls = @($arquivos | Where-Object Extension -eq '.xml')
    $exes = @($arquivos | Where-Object Extension -eq '.exe')

    if ($setup -and $xmls.Count -gt 0) {
        $xml = $xmls[0]
        if ($xmls.Count -gt 1) {
            Write-Host 'Configurações disponíveis:'
            for ($i = 0; $i -lt $xmls.Count; $i++) { Write-Host "  [$($i + 1)] $($xmls[$i].Name)" }
            $escolha = Read-Host 'Escolha a configuração (Enter para cancelar)'
            if (-not ($escolha -match '^\d+$' -and [int]$escolha -ge 1 -and [int]$escolha -le $xmls.Count)) {
                Aviso 'Instalação cancelada.'
                return
            }
            $xml = $xmls[[int]$escolha - 1]
        }
        $arquivo = $setup.FullName
        $argumentos = @('/configure', "`"$($xml.FullName)`"")
        $descricao = "setup.exe /configure $($xml.Name)"
    }
    elseif ($exes.Count -eq 1) {
        $arquivo = $exes[0].FullName
        $argumentos = @()
        $descricao = $exes[0].Name
    }
    else {
        Aviso 'Não encontrei um instalador único na pasta. Abrindo a pasta para escolher manualmente.'
        Start-Process explorer.exe -ArgumentList "`"$PastaOffice365`""
        Escrever-Log 'Instalar Microsoft 365: abriu a pasta do pacote no KRATOS'
        return
    }

    Write-Host "Executando $descricao ..." -ForegroundColor DarkGray
    Write-Host 'A instalação pode demorar vários minutos. Aguarde terminar...' -ForegroundColor DarkGray
    try {
        $params = @{ FilePath = $arquivo; WorkingDirectory = $PastaOffice365; Wait = $true; PassThru = $true; ErrorAction = 'Stop' }
        if ($argumentos.Count) { $params.ArgumentList = $argumentos }
        $proc = Start-Process @params
    }
    catch {
        Erro "Falha ao iniciar o instalador: $($_.Exception.Message)"
        Escrever-Log "Instalar Microsoft 365: falha ao iniciar ($($_.Exception.Message))"
        return
    }
    if ($proc.ExitCode -eq 0) { Ok 'Instalação do Microsoft 365 finalizada.' }
    else { Aviso "O instalador terminou com código $($proc.ExitCode)." }
    Escrever-Log "Instalou Microsoft 365 ($descricao, código $($proc.ExitCode))"
}

# Reparo do Office/Outlook instalado como Click-to-Run (o padrão do Microsoft 365).
function Reparar-Office {
    Titulo 'Reparar Microsoft 365 / Outlook'
    $servico = Get-Service ClickToRunSvc -ErrorAction SilentlyContinue
    if (-not $servico) {
        Erro 'O Office deste PC não é Click-to-Run (ou não está instalado). Use Configurações > Aplicativos > Office > Modificar.'
        Escrever-Log 'Reparar Office: ClickToRunSvc não encontrado'
        return
    }
    if ($servico.Status -ne 'Running') {
        Aviso "O serviço Click-to-Run está $($servico.Status). Tentando iniciar..."
        try { Start-Service ClickToRunSvc -ErrorAction Stop } catch { Erro "Não consegui iniciar o ClickToRunSvc: $($_.Exception.Message)"; return }
    }

    # Arquitetura, idioma e pasta do instalador vêm do registro do Office; se não achar, usa o padrão.
    $config = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration' -ErrorAction SilentlyContinue
    $plataforma = if ($config.Platform) { $config.Platform } else { 'x64' }
    $idioma = if ($config.ClientCulture) { $config.ClientCulture } else { 'pt-br' }
    $pasta = if ($config.ClientFolder) { $config.ClientFolder } else { Join-Path $env:CommonProgramFiles 'Microsoft Shared\ClickToRun' }
    $exe = Join-Path $pasta 'OfficeClickToRun.exe'
    if (-not (Test-Path $exe)) { Erro "Não encontrei $exe"; Escrever-Log 'Reparar Office: OfficeClickToRun.exe não encontrado'; return }

    Write-Host "Office Click-to-Run encontrado ($plataforma, $idioma)."
    Write-Host ''
    Write-Host ' [1] Reparo rápido  - alguns minutos, não precisa de internet'
    Write-Host ' [2] Reparo online  - mais completo, reinstala o Office (precisa de internet, leva mais tempo)'
    Write-Host ' [0] Voltar'
    $tipo = switch ((Read-Host 'Escolha').Trim()) {
        '1' { 'QuickRepair' }
        '2' { 'OnlineRepair' }
        default { $null }
    }
    if (-not $tipo) { return }
    Aviso 'Os programas do Office (Outlook, Word, Excel, Teams...) serão fechados. Salve o que estiver aberto.'
    if (-not (Confirmar 'Continuar?')) { return }

    Write-Host 'Abrindo o reparo do Office. Acompanhe na janela que vai aparecer...' -ForegroundColor DarkGray
    $proc = Start-Process -FilePath $exe -ArgumentList "scenario=Repair platform=$plataforma culture=$idioma RepairType=$tipo DisplayLevel=True" -Wait -PassThru
    if ($proc.ExitCode -eq 0) { Ok 'Reparo do Office finalizado. Peça para a pessoa abrir o Outlook de novo.' }
    else { Aviso "O reparo terminou com código $($proc.ExitCode). Se o problema continuar, tente o reparo online." }
    Escrever-Log "Reparar Office: $tipo (código $($proc.ExitCode))"
}

function Ver-Log {
    Titulo 'Últimas ações registradas neste PC'
    if (Test-Path $Log) { Get-Content $Log -Tail 20 } else { Write-Host 'Ainda não há registros.' }
}

# ---------- Menu ----------

$opcoes = [ordered]@{
    '1'  = @('Limpeza de arquivos temporários', ${function:Limpar-Temporarios})
    '2'  = @('Limpeza Temporários 3.0 (sistema, todos os usuários e navegadores)', ${function:Limpeza-Temporarios3})
    '3'  = @('Verificar e reparar arquivos do Windows (SFC)', ${function:Reparar-ArquivosWindows})
    '4'  = @('Reparar a imagem do Windows (DISM)', ${function:Reparar-ImagemWindows})
    '5'  = @('Verificar o disco C:', ${function:Verificar-Disco})
    '6'  = @('Saúde do disco (HD/SSD)', ${function:Saude-Disco})
    '7'  = @('Ferramenta de diagnóstico de rede (testes, ping, IP, DNS, reset...)', ${function:Menu-Rede})
    '8'  = @('Reconectar Athena', ${function:Reconectar-Athena})
    '9'  = @('Limpar fila de impressão travada', ${function:Limpar-FilaImpressao})
    '10' = @('Limpeza de cache das impressoras de cupom', ${function:Limpar-CacheCupom})
    '11' = @('Listar impressoras', ${function:Listar-Impressoras})
    '12' = @('Instalar impressoras', ${function:Instalar-Impressoras})
    '13' = @('Localizar e testar impressora por setor', ${function:Testar-Impressora})
    '14' = @('Informações do sistema', ${function:Info-Sistema})
    '15' = @('Especificações completas (memória, processador, discos...)', ${function:Especificacoes-Computador})
    '16' = @('Monitor de recursos e processos', ${function:Monitor-Recursos})
    '17' = @('Dispositivos com erro', ${function:Dispositivos-ComErro})
    '18' = @('Atualizar drivers (Windows Update)', ${function:Atualizar-Drivers})
    '19' = @('Backup dos drivers', ${function:Backup-Drivers})
    '20' = @('Procurar atualizações do Windows', ${function:Atualizacoes-Windows})
    '21' = @('Limpar cache do Teams', ${function:Limpar-CacheTeams})
    '22' = @('Reparar Microsoft 365 / Outlook', ${function:Reparar-Office})
    '23' = @('Instalar Power BI Desktop', ${function:Instalar-PowerBI})
    '24' = @('Instalar Microsoft 365 / Office', ${function:Instalar-Office365})
    '25' = @('Ver registro de ações deste PC', ${function:Ver-Log})
}

# Opções que têm menu próprio e não precisam do "Enter para voltar" ao sair.
$semPausa = @('7')

$grupos = [ordered]@{
    'MANUTENÇÃO DO SISTEMA' = '1', '2', '3', '4', '5', '6'
    'REDE E INTERNET'       = '7', '8'
    'IMPRESSÃO'             = '9', '10', '11', '12', '13'
    'DIAGNÓSTICO'           = '14', '15', '16'
    'DRIVERS E ATUALIZAÇÕES' = '17', '18', '19', '20'
    'MICROSOFT 365'         = '21', '22', '23', '24'
    'TI'                    = , '25'
}

function Mostrar-Menu {
    Clear-Host
    $usuario = Obter-UsuarioLogado
    Write-Host '============================================================' -ForegroundColor DarkCyan
    Write-Host '              PAINEL DE SUPORTE DA TI' -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor DarkCyan
    Write-Host (" PC: {0}   Usuário logado: {1}" -f $env:COMPUTERNAME, $(if ($usuario) { $usuario.Nome } else { '-' }))
    foreach ($g in $grupos.Keys) {
        Write-Host ''
        Write-Host "--- $g ---" -ForegroundColor DarkCyan
        foreach ($n in $grupos[$g]) { Write-Host (' [{0,2}] {1}' -f $n, $opcoes[$n][0]) }
    }
    Write-Host ''
    Write-Host ' [ 0] Sair'
    Write-Host ''
}

if (-not (Eh-Admin)) {
    Erro 'Abra pelo "Painel TI.bat" (ou como administrador). Algumas opções precisam de admin.'
    Read-Host 'Enter para sair' | Out-Null
    exit 1
}

Escrever-Log 'Painel aberto'
while ($true) {
    Mostrar-Menu
    $escolha = (Read-Host 'Escolha uma opção').Trim()
    if ($escolha -eq '0') { Escrever-Log 'Painel fechado'; break }
    if ($opcoes.Contains($escolha)) {
        try { & $opcoes[$escolha][1] }
        catch { Erro $_.Exception.Message; Escrever-Log "ERRO na opção ${escolha}: $($_.Exception.Message)" }
        if ($escolha -notin $semPausa) { Pausar }
    } else {
        Aviso 'Opção inválida.'
        Start-Sleep -Seconds 1
    }
}
