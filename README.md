<div align="center">

# 🌙 modo-noturno

**Sua máquina parece desligada. Seus processos continuam trabalhando.**

Tela apagada, sessão bloqueada, nada de suspensão — enquanto builds, downloads,
servidores e jobs seguem rodando a noite inteira no Windows.

[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE?logo=powershell&logoColor=white)](https://learn.microsoft.com/powershell/)
[![Windows](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D6?logo=windows&logoColor=white)](#requisitos)
[![License](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)
[![Sem dependências](https://img.shields.io/badge/depend%C3%AAncias-nenhuma-lightgrey)](#requisitos)

</div>

---

## O problema

Você deixa um build longo rodando e sai. Meia hora depois o Windows suspende a
máquina e o trabalho para no meio. A alternativa óbvia — deixar tudo ligado — faz
o quarto virar um letreiro: monitor aceso a noite inteira, sessão aberta.

O que se quer é o meio-termo: **aparência de desligada, comportamento de ligada.**

## O que o script faz

| Passo | Efeito |
|:--|:--|
| 🔋 Zera os tempos de energia | Nunca suspender, nunca hibernar, nunca desligar disco |
| 🖥️ Tela em 1 minuto | Se algo acender o monitor durante a noite, ele volta a apagar sozinho |
| 🔒 Bloqueia a sessão | `LockWorkStation` — só o que precisa de GUI para de funcionar |
| 🌑 Apaga o monitor na hora | Sinal `SC_MONITORPOWER` via broadcast, sem esperar o timeout |
| 💾 Guarda seus valores originais | `modo-noturno.backup.json`, restaurado fielmente de manhã |

E o mais importante: **`-Restore` devolve exatamente o que estava antes** — nada de
"achismo" sobre quais eram as suas configurações de energia.

## Requisitos

- Windows 10 ou 11
- Windows PowerShell 5.1 (o que já vem no sistema) ou PowerShell 7+
- **Não precisa de administrador** para o uso normal.
  Só o diagnóstico opcional `powercfg /requests` exige elevação — sem ela, o
  script apenas imprime uma dica e segue.

## Instalação

```powershell
git clone https://github.com/salemarsm/modo-noturno.git
cd modo-noturno
```

Ou baixe o ZIP pelo botão **Code → Download ZIP** e extraia onde preferir.

> [!TIP]
> Se o PowerShell recusar a execução, use `-ExecutionPolicy Bypass` como nos
> exemplos abaixo — assim você não precisa afrouxar a política do sistema inteiro.

## Uso

```powershell
# entrar no modo noturno (bloqueia a sessão e apaga a tela após 3s)
powershell -ExecutionPolicy Bypass -File .\modo-noturno.ps1

# de manhã: devolver a configuração de energia original
powershell -ExecutionPolicy Bypass -File .\modo-noturno.ps1 -Restore

# aplicar a energia sem bloquear nem apagar a tela (útil para testar)
powershell -ExecutionPolicy Bypass -File .\modo-noturno.ps1 -NoLock
```

| Parâmetro | O que faz |
|:--|:--|
| *(nenhum)* | Aplica o modo noturno completo: energia + bloqueio + tela apagada |
| `-Restore` | Restaura os valores salvos e apaga o arquivo de backup |
| `-NoLock` | Aplica só a parte de energia e apaga a tela, sem bloquear a sessão |

Mexer no mouse reacende o monitor. Para apagar de novo sem desbloquear a sessão,
basta rodar o script outra vez com `-NoLock`.

## Agendamento automático

```powershell
# padrão: ativa às 17:10, restaura às 09:00
powershell -ExecutionPolicy Bypass -File .\instalar-tarefas.ps1

# horários personalizados
powershell -ExecutionPolicy Bypass -File .\instalar-tarefas.ps1 -HoraNoite 22:30 -HoraDia 07:00

# remover as tarefas
powershell -ExecutionPolicy Bypass -File .\instalar-tarefas.ps1 -Remover
```

Isso cria duas tarefas no Agendador do Windows:

| Tarefa | Gatilho | Ação |
|:--|:--|:--|
| `ModoNoturno-Ativar` | diário, hora da noite | modo noturno completo |
| `ModoNoturno-Restaurar` | diário, hora da manhã | `-Restore` |

Duas decisões de projeto que valem explicação:

- Ambas rodam **no contexto do usuário interativo**. Como `SYSTEM`, o bloqueio de
  tela simplesmente não acontece — não existe desktop interativo para bloquear.
- Só a tarefa da manhã tem `StartWhenAvailable` (recupera execução perdida). Se a
  da noite também tivesse, ligar o PC às 22h bloquearia a tela no mesmo instante,
  porque o gatilho das 17:10 ficou para trás.

### Pular uma noite

```powershell
Disable-ScheduledTask -TaskName 'ModoNoturno-Ativar'   # hoje não
Enable-ScheduledTask  -TaskName 'ModoNoturno-Ativar'   # de volta ao normal
```

> [!WARNING]
> Rodar `instalar-tarefas.ps1` de novo **reabilita** uma tarefa que estava
> desativada — o registro é recriado do zero (`-Force`). Se você desativou a
> tarefa da noite de propósito, desative outra vez depois de reinstalar.

## Como funciona por dentro

O script fala com o `powercfg` por **GUID**, não por nome amigável — assim ele
funciona igual em Windows em português, inglês ou qualquer outro idioma.

| Configuração | GUID |
|:--|:--|
| Suspender após (`STANDBYIDLE`) | `29f6c1db-86da-48c5-9fdb-f2b67b1f44da` |
| Hibernar após (`HIBERNATEIDLE`) | `9d7815a6-7ee4-497e-8888-515a05f02364` |
| Apagar vídeo após (`VIDEOIDLE`) | `3c0bc021-c8a8-4e07-a973-6b14cbcb2b7e` |
| Desligar disco após (`DISKIDLE`) | `6738e2c4-e8a5-4a42-b16a-e040e769756e` |
| Fechar a tampa (`LIDACTION`) | `5ca83367-6e45-459f-a27b-476b1d01c936` |
| Botão de energia (`PBUTTONACTION`) | `7648efa3-dd9c-4e3e-b566-50f929386280` |

<details>
<summary><b>A pegadinha de ler valores do <code>powercfg /query</code></b></summary>

Para configurações de intervalo, a saída traz **mínimo, máximo e incremento em
hexadecimal antes dos valores atuais**:

```
Configuração Mínima Possível: 0x00000000
Configuração Máxima Possível: 0xffffffff
Incremento de Configurações Possíveis: 0x00000001
Índice de Configurações de Correntes Alternadas Atuais: 0x0000003c   <- AC (o que interessa)
Índice de Configurações de Correntes Contínuas Atuais: 0x000000b4    <- DC
```

Pegar o primeiro hexadecimal devolve `0` (o mínimo) em vez do valor real — um erro
silencioso que estraga o backup. O script pega sempre o **penúltimo** hexadecimal,
que é o valor AC tanto em configurações de intervalo quanto nas de lista.

</details>

## Limitações

Honestidade sobre o que isto **não** resolve:

- **Botão de energia.** O script tenta torná-lo inerte, mas várias máquinas não
  expõem `PBUTTONACTION` ao `powercfg` — nesses casos ele é ignorado e o botão
  continua desligando o PC de verdade. Ajuste pelo Painel de Controle ou pela BIOS.
- **LEDs, ventoinhas e barulho.** Luz do gabinete, backlight do teclado e LED de
  energia são firmware/fabricante, não Windows. Nenhum `powercfg` apaga isso.
- **Áudio e notificações** não são silenciados. Use o Não Perturbe do Windows.
- **Automação de GUI quebra** com a sessão bloqueada: cliques sintéticos,
  screenshots de janela e testes de UI precisam de desktop desbloqueado. Builds,
  servidores, downloads e jobs de linha de comando seguem normalmente.
- **Só o perfil "na tomada" (`-ac`)** é configurado. Em notebook, o perfil de
  bateria fica intocado.
- **Modern Standby (S0):** em máquinas onde o firmware força a entrada em standby,
  o timeout zerado ajuda, mas não é garantia absoluta.

## Desinstalar

```powershell
powershell -ExecutionPolicy Bypass -File .\instalar-tarefas.ps1 -Remover
powershell -ExecutionPolicy Bypass -File .\modo-noturno.ps1 -Restore
```

Depois é só apagar a pasta. O script não escreve em registro, não instala serviço
e não deixa nada para trás além do `modo-noturno.backup.json`, que some no
`-Restore`.

## Licença

[MIT](LICENSE)
