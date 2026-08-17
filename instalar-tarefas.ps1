<#
.SYNOPSIS
  Registra (ou remove) as tarefas agendadas do modo noturno.

.DESCRIPTION
  Cria duas tarefas no Agendador do Windows, ambas no contexto do usuario
  interativo -- exigencia do bloqueio de sessao, que nao funciona como SYSTEM:

    ModoNoturno-Ativar     -> executa modo-noturno.ps1
    ModoNoturno-Restaurar  -> executa modo-noturno.ps1 -Restore

.EXAMPLE
  .\instalar-tarefas.ps1
  .\instalar-tarefas.ps1 -HoraNoite 22:30 -HoraDia 07:00
  .\instalar-tarefas.ps1 -Remover
#>
[CmdletBinding()]
param(
    [ValidatePattern('^\d{1,2}:\d{2}$')][string]$HoraNoite = '17:10',
    [ValidatePattern('^\d{1,2}:\d{2}$')][string]$HoraDia   = '09:00',
    [switch]$Remover
)

$ErrorActionPreference = 'Stop'
$TarefaNoite = 'ModoNoturno-Ativar'
$TarefaDia   = 'ModoNoturno-Restaurar'

if ($Remover) {
    foreach ($nome in @($TarefaNoite, $TarefaDia)) {
        if (Get-ScheduledTask -TaskName $nome -ErrorAction SilentlyContinue) {
            Unregister-ScheduledTask -TaskName $nome -Confirm:$false
            Write-Host "Removida: $nome" -ForegroundColor Yellow
        } else {
            Write-Host "Nao existia: $nome" -ForegroundColor DarkGray
        }
    }
    return
}

$script = Join-Path $PSScriptRoot 'modo-noturno.ps1'
if (-not (Test-Path $script)) { throw "modo-noturno.ps1 nao encontrado em $PSScriptRoot" }

function ConvertTo-HoraDeHoje([string]$hhmm) {
    $p = $hhmm -split ':'
    [datetime]::Today.AddHours([int]$p[0]).AddMinutes([int]$p[1])
}

$ps        = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" `
                                        -LogonType Interactive -RunLevel Limited
$comuns    = @{
    AllowStartIfOnBatteries    = $true
    DontStopIfGoingOnBatteries = $true
    ExecutionTimeLimit         = [TimeSpan]::Zero
    MultipleInstances          = 'IgnoreNew'
}

# --- Tarefa da noite ---------------------------------------------------------
# Sem StartWhenAvailable de proposito: ligar o PC as 22h nao deve bloquear a
# tela na hora so porque o gatilho das 17:10 foi perdido.
$acaoNoite = New-ScheduledTaskAction -Execute $ps `
    -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`""
Register-ScheduledTask -TaskName $TarefaNoite `
    -Action    $acaoNoite `
    -Trigger   (New-ScheduledTaskTrigger -Daily -At (ConvertTo-HoraDeHoje $HoraNoite)) `
    -Settings  (New-ScheduledTaskSettingsSet @comuns) `
    -Principal $principal `
    -Description 'Tela apagada + sessao bloqueada, sem suspender (processos seguem rodando)' `
    -Force | Out-Null

# --- Tarefa da manha ---------------------------------------------------------
# Com StartWhenAvailable: se o PC estava desligado, restaura ao ligar.
$acaoDia = New-ScheduledTaskAction -Execute $ps `
    -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`" -Restore"
Register-ScheduledTask -TaskName $TarefaDia `
    -Action    $acaoDia `
    -Trigger   (New-ScheduledTaskTrigger -Daily -At (ConvertTo-HoraDeHoje $HoraDia)) `
    -Settings  (New-ScheduledTaskSettingsSet @comuns -StartWhenAvailable) `
    -Principal $principal `
    -Description 'Restaura a configuracao de energia diurna' `
    -Force | Out-Null

Write-Host "Tarefas registradas:" -ForegroundColor Green
Get-ScheduledTask -TaskName 'ModoNoturno-*' |
    Get-ScheduledTaskInfo |
    Select-Object TaskName, NextRunTime |
    Format-Table -AutoSize
