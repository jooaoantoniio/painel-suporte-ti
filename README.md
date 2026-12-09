# Painel de Suporte TI

Painel em PowerShell para o suporte do dia a dia nas máquinas Windows: limpeza de temporários, fila de impressão, cache do Teams, diagnóstico de hardware e outras rotinas. Registra tudo o que foi feito em um log.

![Menu principal do Painel de Suporte TI](docs/painel.png)

Para abrir, dê dois cliques em `Abrir Painel TI.bat` (pede permissão de administrador).

Na seção **REDE E INTERNET**, a opção **Reconectar Athena** verifica se o servidor
está acessível, remapeia `I:` para `\\athena\Users` e abre a unidade.

Na seção **IMPRESSÃO**, use **Localizar e testar impressora por setor** para buscar
uma impressora instalada pelo nome/setor, conferir o IP e executar `Test-NetConnection`.

Na seção **MICROSOFT 365**, use **Instalar Power BI Desktop** para abrir a página
oficial de download da Microsoft ou **Instalar Microsoft 365 / Office** para instalar
o pacote do Office que fica no servidor KRATOS (`RepositorioTI\Documentação TIC\Instalação Pacotes Office\Office 365`).
Essa opção só funciona na rede interna ou pela VPN.
