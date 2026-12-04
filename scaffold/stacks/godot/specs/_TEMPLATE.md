---
id: {{ID}}
title: {{TITLE}}
status: draft
author: {{AUTHOR}}
created_at: {{DATE}}
frozen_at:
amends:
---

# {{ID}} — {{TITLE}}

## 1. Requisito funzionale
Cosa deve poter fare il giocatore / il sistema. Comportamenti osservabili, casi limite.

- RF-1:
- RF-2:

## 2. Struttura
Scene, nodi, script, risorse, segnali, autoload coinvolti. Schema o elenco.

## 3. Impatto sul codice
| Area / file | Nuovo / Modifica | Note |
|---|---|---|
| `res://game/...` | | |

Rischi, conflitti probabili con altri lavori, impatto su web/mobile (performance, input touch).

## 4. Fuori scopo
Cosa NON fa questa spec.

## 5. Task
Generati con `tools/task.sh new-task {{ID}} "Titolo"` → `tasks/{{ID}}/`.
Atomici: un task = un ramo = una PR, chiudibile in ≤ 1 giorno, con criteri di accettazione verificabili.
