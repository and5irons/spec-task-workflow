# spec-task-workflow

Flusso di lavoro per team piccoli e per agenti AI come Claude Code: **spec → task atomici → freeze → prenotazione → chiusura**,
tutto con git e un solo script. Nessuna dipendenza oltre a `git`, `bash`, `awk`, `sed` (macOS, Linux, Git Bash su Windows).

Regola d'oro: **nessuno sviluppa senza una spec congelata e un task prenotato da sé.**

## Esempio d'uso

Vuoi aggiungere un filtro per stato alla lista ordini. Apri l'agente nel repository
del progetto. Se manca `.taskflow`, parti dall'[installazione](#installazione-in-un-progetto).

1. Con il prompt qui sotto l'agente prepara una spec in bozza ed esamina i file coinvolti.
   Può proporre un task per la logica del filtro con i relativi test e un secondo per
   collegare il filtro alla schermata, se i due interventi si possono verificare separatamente.
2. Controlla i criteri, i file e le dipendenze. Registra la bozza sul ramo di integrazione,
   pubblicala se il flusso usa un remoto e congela la spec con
   `bash tools/task.sh freeze SPEC-NNN`, usando l'ID effettivo.
3. Usa `bash tools/task.sh available` per vedere i task prenotabili. Scegline uno con
   `bash tools/task.sh claim T-NNN-NN` e lavora sui file indicati. Dopo aver verificato
   i criteri, chiudi il task con `finish` secondo la modalità configurata nel progetto.

### Prompt da copiare

```text
Usa la skill spec-task-workflow nel repository aperto.
Prepara la spec per aggiungere alla lista ordini il filtro Tutti, In corso e Completati.
La vista iniziale mostra tutti gli ordini. Selezionare uno stato mostra solo gli ordini
di quello stato. Se non ci sono risultati, usa il messaggio di lista vuota del progetto.

Leggi il codice e la configurazione .taskflow. Adatta il piano allo stack che trovi.
Crea una spec in bozza e task atomici con file coinvolti, dipendenze reali, criteri
osservabili e comandi di verifica mirati. Indicami quale task partirebbe per primo.
Fermati alla bozza e mostrami la spec e i task per l'approvazione del freeze.
```

## Il flusso

```mermaid
flowchart TD
    S1["new-spec 'Titolo'<br/>specs/SPEC-NNN-*.md · draft"] --> S2[compila: requisiti · struttura ·<br/>impatto sul codice · fuori scopo]
    S2 --> S3["new-task SPEC-NNN 'Titolo'<br/>tasks/SPEC-NNN/T-NNN-NN-*.md"]
    S3 --> S4[commit + push<br/>revisione dei colleghi]
    S4 --> S5["freeze SPEC-NNN<br/>da qui la spec non si modifica"]
    S5 --> T1["available → claim T-NNN-NN<br/>push su develop = lock<br/>ramo task/T-NNN-NN-*"]
    T1 --> T2[sviluppo e commit sul ramo]
    T2 --> T3{com'è andata?}
    T3 -- finito --> T4["finish<br/>commit · push · merge su develop · task done"]
    T3 -- mi fermo --> T5["pause 'motivo'<br/>ramo salvato · task libero"]
    T5 --> T1
    T4 --> T6[tutti i task done → spec done]
```

Cambiano i requisiti dopo il freeze? Non si tocca la spec: se ne scrive una nuova con `amends: SPEC-NNN`.

### Stati

```mermaid
stateDiagram-v2
    direction LR
    state "Spec" as spec {
        state "done" as spec_done
        draft --> frozen: freeze
        frozen --> spec_done: ultimo task done
    }
    state "Task" as task {
        state "in-progress" as in_progress
        state "done" as task_done
        todo --> in_progress: claim
        in_progress --> task_done: finish
        in_progress --> suspended: pause
        suspended --> in_progress: claim (stesso ramo)
    }
```

### Come funziona il lock
Prenotare un task è un commit pushato sul ramo di integrazione. Git accetta un solo push alla volta sulla stessa base,
quindi la corsa ha un solo vincitore. Non servono server né database.

```mermaid
sequenceDiagram
    participant A as Alice
    participant G as develop (remoto)
    participant B as Bob
    A->>G: claim T-001-02 (push)
    B->>G: claim T-001-02 (push)
    G-->>A: ✓ accettato
    G-->>B: ✗ rifiutato (non fast-forward)
    B->>G: pull
    Note over B: lo script rilegge il task:<br/>"già prenotato da Alice" → si ferma
```

## Esempio completo

Output reale dello script su un progetto di prova.

```console
$ bash tools/task.sh new-spec "Login con email"
✓ Creata specs/SPEC-000-login-con-email.md — compilala, poi aggiungi i task con: task.sh new-task SPEC-000 "Titolo"
$ bash tools/task.sh new-task SPEC-000 "Schermata di login"
✓ Creato tasks/SPEC-000/T-000-01-schermata-di-login.md
$ bash tools/task.sh new-task SPEC-000 "Chiamata API di autenticazione"
✓ Creato tasks/SPEC-000/T-000-02-chiamata-api-di-autenticazione.md
$ bash tools/task.sh new-task SPEC-000 "Salvataggio sessione" --depends T-000-02
✓ Creato tasks/SPEC-000/T-000-03-salvataggio-sessione.md
$ git add -A && git commit -m "SPEC-000 in draft" && git push
$ bash tools/task.sh freeze SPEC-000
✓ SPEC-000 congelata: i task sono prenotabili.
$ bash tools/task.sh available
T-000-01   todo       Schermata di login
T-000-02   todo       Chiamata API di autenticazione
$ bash tools/task.sh claim T-000-01
✓ T-000-01 prenotato da luca.
✓ Sei sul ramo task/T-000-01-schermata-di-login — buon lavoro.
$ bash tools/task.sh list
SPEC       STATO    TITOLO
SPEC-000   frozen   Login con email

TASK       STATO        OWNER              TITOLO
T-000-01   in-progress  luca               Schermata di login
T-000-02   todo                            Chiamata API di autenticazione
T-000-03   todo                            Salvataggio sessione
$ bash tools/task.sh finish
→ Salvo e pusho task/T-000-01-schermata-di-login...
✓ T-000-01 chiuso: mergiato su develop e pushato. Sei su develop.
$ bash tools/task.sh claim T-000-03
✗ Dipendenza T-000-02 non completata
```

### Una spec compilata (estratto)
```markdown
---
id: SPEC-000
title: Login con email
status: frozen
author: luca
created_at: 2026-12-04T09:10Z
frozen_at: 2026-12-04T11:02Z
amends:
---

## 1. Requisito funzionale
- RF-1: l'utente entra con email e password; con credenziali errate vede un messaggio, non un crash.
- RF-2: la sessione resta attiva alla riapertura dell'app per 30 giorni.

## 2. Struttura
Modulo `feature-auth`: `LoginScreen` (Compose), `LoginViewModel`, `AuthRepository` (Ktor), `SessionStore` (DataStore).

## 3. Impatto sul codice
| Area / file | Nuovo / Modifica | Note |
|---|---|---|
| `feature-auth/` | Nuovo | modulo intero |
| `app/navigation/NavGraph.kt` | Modifica | rotta iniziale condizionata alla sessione |

## 4. Fuori scopo
Login social, recupero password.
```

### Un task chiuso (estratto)
```markdown
---
id: T-000-01
spec: SPEC-000
title: Schermata di login
status: done
owner: luca
claimed_at: 2026-12-04T11:05Z
branch: task/T-000-01-schermata-di-login
depends_on:
---

## Obiettivo
La schermata di login esiste ed è raggiungibile all'avvio senza sessione.

## File toccati
- `feature-auth/src/commonMain/.../LoginScreen.kt`
- `feature-auth/src/commonMain/.../LoginViewModel.kt`

## Criteri di accettazione
- [x] Campi email e password, bottone disabilitato finché i campi sono vuoti
- [x] Build e test passano, nessuna regressione

## Log
- 2026-12-04T11:05Z — luca — claim (era todo)
- 2026-12-04T15:40Z — luca — done
```
Il blocco `## Log` e i campi `status/owner/claimed_at/branch` li scrive solo lo script.

## Con Claude

| Chiedi | Claude fa |
|---|---|
| *"Imposta il flusso spec/task su questo progetto"* | ispeziona il repo, lancia l'installer, adatta template e `CLAUDE.md`, prepara `SPEC-000` di bootstrap |
| *"Scrivi la spec per il login con email"* | `new-spec`, compila le sezioni, la scompone in task atomici con `new-task` |
| *"Cosa posso prendere?"* | `available`, e prenota con `claim` solo dopo la tua conferma |
| *"Ho finito"* / *"mi fermo qui"* | spunta i criteri verificati, poi `finish` oppure `pause "motivo"` |

Il `CLAUDE.md` installato nel progetto vincola anche l'agente: lavora solo su un task prenotato dall'utente,
tocca solo i file elencati, non modifica mai una spec congelata.

## Installazione in un progetto
```bash
git clone https://github.com/and5irons/spec-task-workflow.git ~/spec-task-workflow
cd /percorso/del/tuo/progetto            # un repository git
~/spec-task-workflow/install.sh --stack godot      # oppure: --stack generic
git add -A && git commit -m "chore: flusso spec/task" && git push
```
Opzioni: `--stack godot|generic`, `--base <ramo>` (default `develop`), `--ci github|gitlab|none`,
`--update` (aggiorna solo `tools/` e `WORKFLOW.md`), `--force`.
Ogni collega, una volta per clone: `bash tools/task.sh install-hooks`.

Cosa installa: `tools/task.sh`, `tools/hooks/pre-commit`, `specs/_TEMPLATE.md`, `tasks/_TEMPLATE.md`, `WORKFLOW.md`,
`.taskflow`, la CI, una sezione in `CLAUDE.md` e le regole di fine riga in `.gitattributes`. Non fa commit.

## Comandi
| Comando | Cosa fa |
|---|---|
| `task.sh new-spec "Titolo"` | crea la spec in `draft` |
| `task.sh new-task SPEC-NNN "Titolo" [--depends T-..]` | aggiunge un task atomico |
| `task.sh freeze SPEC-NNN` | congela la spec |
| `task.sh available` | task prenotabili adesso |
| `task.sh claim T-NNN-NN` | prenota (push = lock) e crea il ramo `task/…` |
| **`task.sh finish`** | **chiude tutto: commit + push + merge su develop + push + task done** |
| `task.sh pause "motivo"` | sospende: salva e pusha il ramo, libera il task |
| `task.sh finish T-.. -- file…` | (modalità locale) committa solo quei file e chiude il task |
| `task.sh list [stato]` · `mine` · `check` | panoramica, i miei task, validazioni |

`finish` e `pause` si fermano prima di toccare develop se il task non è tuo; `--force` solo se concordato.
Il dettaglio è in [`WORKFLOW.md`](scaffold/common/WORKFLOW.md), che viene copiato nel progetto.

## Modalità locale: più agenti nella stessa cartella
Quando sullo stesso PC lavorano due agenti (es. Claude e Codex) nella **stessa cartella**, i rami e il push a ogni
prenotazione non servono: basta il commit. Installa con `--local` (o metti `PUSH=0` e `BRANCHES=0` in `.taskflow`).

```bash
export TASKFLOW_ME=claude-code              # ogni agente il suo nome owner
bash tools/task.sh claim T-002-01           # commit locale = lock (mutex .git/taskflow.lock)
# … lavoro sui soli "File toccati" …
bash tools/task.sh finish T-002-01 -- src/scene/Canvas.tsx src/scene/coords.ts
git push                                    # quando vuoi: una sola pipeline
```

Due claim contemporanei dello stesso task: vince il primo, il secondo si ferma. `finish`/`pause` committano solo i file
indicati: niente `git add -A` sul lavoro dell'altro agente.

## Garanzie
- Spec congelata ⇒ non modificabile (pre-commit locale + CI sulla PR).
- `claim` rifiutato se la spec non è congelata, se il task è già preso o se una dipendenza non è `done`.
- `freeze` rifiutato se la spec non ha task o se spec e task nuovi non sono ancora committati.
- Quando tutti i task di una spec sono `done`, la spec passa da sola a `done`.

## Problemi comuni
| Errore | Rimedio |
|---|---|
| `Push rifiutato … (n/3)` | Normale: qualcuno ha pushato prima, lo script riallinea da solo. |
| `Conflitto nel merge con develop` | Sul ramo del task: `git merge develop`, risolvi, rilancia `finish`. |
| `Operazione da fare su 'develop'` | `claim` e `freeze` si lanciano da develop. |
| `File nuovi non committati in specs/ o tasks/` | Committa e pusha spec e task prima di `freeze`. |

## Test
`bash tests/test.sh` — collaudo end-to-end con un remoto locale e due colleghi, inclusa la corsa sul claim.
Gira in CI su Linux e macOS.

## Licenza
MIT.
