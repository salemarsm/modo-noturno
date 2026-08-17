<#
.SYNOPSIS
  Modo noturno: maquina parece desligada (tela apagada + sessao bloqueada),
  mas nada suspende e os processos continuam rodando.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\modo-noturno.ps1
  powershell -ExecutionPolicy Bypass -File .\modo-noturno.ps1 -Restore
#>
[CmdletBinding()]
param(
    [switch]$Restore,
    [switch]$NoLock
)

$ErrorActionPreference = 'Stop'
$BackupFile = Join-Path $PSScriptRoot 'modo-noturno.backup.json'

# GUIDs de energia (estaveis em qualquer idioma do Windows)
$SUB_BUTTONS    = '4f971e89-eebd-4455-a8de-9e59040e7347'
$LIDACTION      = '5ca83367-6e45-459f-a27b-476b1d01c936'
$PBUTTONACTION  = '7648efa3-dd9c-4e3e-b566-50f929386280'
$SUB_SLEEP      = '238c9fa8-0aad-41ed-83f4-97be242c8f20'
$STANDBYIDLE    = '29f6c1db-86da-48c5-9fdb-f2b67b1f44da'
$HIBERNATEIDLE  = '9d7815a6-7ee4-497e-8888-515a05f02364'
$SUB_VIDEO      = '7516b95f-f776-4464-8c53-06167f40cc99'
$VIDEOIDLE      = '3c0bc021-c8a8-4e07-a973-6b14cbcb2b7e'
$SUB_DISK       = '0012ee47-9041-4b5d-9b77-535fba8b1442'
$DISKIDLE       = '6738e2c4-e8a5-4a42-b16a-e040e769756e'

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object Security.Principal.WindowsPrincipal $id).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Le o valor AC atual de uma configuracao. Retorna inteiro (segundos p/ timeouts).
function Get-AcValue([string]$Sub, [string]$Setting) {
    $out = powercfg /query SCHEME_CURRENT $Sub $Setting 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $out) { return $null }
    # Em settings de intervalo o powercfg imprime min/max/incremento em hex ANTES
    # dos valores atuais. Os dois ultimos hex sao sempre: AC (penultimo) e DC (ultimo).
    $hex = @($out | Select-String -Pattern '0x[0-9a-fA-F]{8}' -AllMatches |
             ForEach-Object { $_.Matches } | ForEach-Object { $_.Value })
    if ($hex.Count -lt 2) { return $null }
    [Convert]::ToInt64($hex[$hex.Count - 2], 16)
}

function Set-AcValue([string]$Sub, [string]$Setting, $Value) {
    # Configuracoes inexistentes na maquina (ex.: tampa num desktop) sao ignoradas
    if ($null -eq $Value) { return }
    powercfg /setacvalueindex SCHEME_CURRENT $Sub $Setting ([int]$Value) 2>$null | Out-Null
}

function Disable-Monitor {
    Add-Type -Namespace Native -Name Win32 -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern int SendMessage(int hWnd, int hMsg, int wParam, int lParam);
'@ -ErrorAction SilentlyContinue
    # HWND_BROADCAST=0xFFFF, WM_SYSCOMMAND=0x0112, SC_MONITORPOWER=0xF170, 2=desligar
    [Native.Win32]::SendMessage(0xFFFF, 0x0112, 0xF170, 2) | Out-Null
}

if (-not (Test-Admin)) {
    Write-Warning "Rodando sem privilegios de administrador. Se o powercfg falhar, reabra o PowerShell como administrador."
}

# ---------------------------------------------------------------- RESTAURAR --
if ($Restore) {
    if (-not (Test-Path $BackupFile)) {
        # Situacao normal quando a tarefa agendada roda sem o modo noturno ter sido ativado
        Write-Host "Nada a restaurar: modo noturno nao esta ativo." -ForegroundColor DarkGray
        return
    }
    $b = Get-Content $BackupFile -Raw | ConvertFrom-Json

    function Restore-Timeout([string]$Name, $Seconds) {
        if ($null -eq $Seconds) { return }
        powercfg /change $Name ([int]([math]::Round($Seconds / 60))) | Out-Null
    }
    Restore-Timeout 'standby-timeout-ac'   $b.StandbyAc
    Restore-Timeout 'hibernate-timeout-ac' $b.HibernateAc
    Restore-Timeout 'disk-timeout-ac'      $b.DiskAc
    Restore-Timeout 'monitor-timeout-ac'   $b.MonitorAc
    Set-AcValue $SUB_BUTTONS $LIDACTION     $b.LidAc
    Set-AcValue $SUB_BUTTONS $PBUTTONACTION $b.PowerButtonAc
    powercfg /setactive SCHEME_CURRENT | Out-Null

    Remove-Item $BackupFile -Force
    Write-Host "Configuracao de energia restaurada aos valores anteriores." -ForegroundColor Green
    return
}

# ------------------------------------------------------------- MODO NOTURNO --
if (Test-Path $BackupFile) {
    Write-Host "Modo noturno ja estava ativo (backup preservado). Apenas bloqueando e apagando a tela." -ForegroundColor Yellow
} else {
    $backup = @{
        StandbyAc     = Get-AcValue $SUB_SLEEP  $STANDBYIDLE
        HibernateAc   = Get-AcValue $SUB_SLEEP  $HIBERNATEIDLE
        MonitorAc     = Get-AcValue $SUB_VIDEO  $VIDEOIDLE
        DiskAc        = Get-AcValue $SUB_DISK   $DISKIDLE
        LidAc         = Get-AcValue $SUB_BUTTONS $LIDACTION
        PowerButtonAc = Get-AcValue $SUB_BUTTONS $PBUTTONACTION
    }
    $backup | ConvertTo-Json | Set-Content -Path $BackupFile -Encoding UTF8
    Write-Host "Valores atuais salvos em $BackupFile"

    # Nada suspende, hiberna ou desliga disco na tomada
    powercfg /change standby-timeout-ac   0 | Out-Null
    powercfg /change hibernate-timeout-ac 0 | Out-Null
    powercfg /change disk-timeout-ac      0 | Out-Null
    # Tela apaga sozinha em 1 min caso algo a acorde durante a noite
    powercfg /change monitor-timeout-ac   1 | Out-Null

    # Tampa fechada e botao power = nao fazer nada (0), so se existirem nesta maquina
    if ($null -ne $backup.LidAc)         { Set-AcValue $SUB_BUTTONS $LIDACTION     0 }
    if ($null -ne $backup.PowerButtonAc) { Set-AcValue $SUB_BUTTONS $PBUTTONACTION 0 }
    powercfg /setactive SCHEME_CURRENT | Out-Null
    Write-Host "Energia: suspender/hibernar desativados; tampa e botao power inertes." -ForegroundColor Green
}

Write-Host ""
if (Test-Admin) {
    Write-Host "Quem esta segurando o sistema acordado agora:" -ForegroundColor Cyan
    powercfg /requests
} else {
    Write-Host "Dica: rode como administrador para ver 'powercfg /requests' (quem segura o sistema acordado)." -ForegroundColor DarkGray
}

if (-not $NoLock) {
    Write-Host ""
    Write-Host "Bloqueando a sessao e apagando a tela em 3s... (mexer no mouse reacende o monitor)" -ForegroundColor Cyan
    Start-Sleep -Seconds 3
    rundll32.exe user32.dll,LockWorkStation
    Start-Sleep -Seconds 2
}
Disable-Monitor
