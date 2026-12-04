# spec-task-workflow

Flusso di lavoro per team piccoli (e per agenti AI come Claude Code): **spec → task atomici → freeze → prenotazione → chiusura**, tutto con git e un solo script. Nessuna dipendenza oltre a `git`, `bash`, `awk`, `sed` (macOS, Linux, Git Bash su Windows).

Regola d'oro: **nessuno sviluppa senza una spec congelata e un task prenotato da sé.**

## Come funziona il lock
Prenotare un task è un commit pushato sul ramo di integrazione (`develop`). Se due colleghi prenotano insieme, il secondo push è rifiutato: lo script riallinea, vede il task già preso e si ferma. Non servono server né database.

## Installazione in un progetto
```bash
git clone https://github.com/and5irons/claudeskill.git ~/skills
cd /percorso/del/tuo/progetto            # un repository git
~/skills/spec-task-workflow/install.sh --stack godot      # oppure: --stack generic
git add -A && git commit -m "chore: flusso spec/task" && git push
```
Opzioni: `--stack godot|generic`, `--base <ramo>` (default `develop`), `--ci github|gitlab|none`, `--update` (aggiorna solo `tools/` e `WORKFLOW.md`), `--force`.
Ogni collega, una volta per clone: `bash tools/task.sh install-hooks`.

Cosa installa: `tools/task.sh`, `tools/hooks/pre-commit`, `specs/_TEMPLATE.md`, `tasks/_TEMPLATE.md`, `WORKFLOW.md`, `.taskflow`, la CI, una sezione in `CLAUDE.md` e le regole di fine riga in `.gitattributes`. Non fa commit.

## Uso quotidiano
| Comando | Cosa fa |
|---|---|
| `task.sh new-spec "Titolo"` | crea la spec in `draft` |
| `task.sh new-task SPEC-NNN "Titolo" [--depends T-..]` | aggiunge un task atomico |
| `task.sh freeze SPEC-NNN` | congela la spec (da qui non si modifica più) |
| `task.sh available` | task prenotabili adesso |
| `task.sh claim T-NNN-NN` | prenota (push = lock) e crea il ramo `task/…` |
| **`task.sh finish`** | **chiude tutto: commit + push + merge su develop + push + task done** |
| `task.sh pause "motivo"` | sospende: salva e pusha il ramo, libera il task |
| `task.sh list [stato]` · `mine` · `check` | panoramica, i miei task, validazioni |

Il dettaglio del flusso, gli stati e le regole sono in [`WORKFLOW.md`](scaffold/common/WORKFLOW.md) (copiato nel progetto).

## Garanzie
- Spec congelata ⇒ non modificabile (pre-commit locale + CI sulla PR). Un cambio di requisiti è una nuova spec con `amends:`.
- `claim` rifiutato se la spec non è congelata, se il task è già preso o se una dipendenza non è `done`.
- `freeze` rifiutato se la spec non ha task o se spec/task nuovi non sono ancora committati.
- Quando tutti i task di una spec sono `done`, la spec passa da sola a `done`.

## Come skill di Claude
Il repo è anche una skill ([`SKILL.md`](SKILL.md)): caricala come skill e chiedi "imposta il flusso spec/task su questo progetto".

## Test
`bash tests/test.sh` — collaudo end-to-end con un remoto locale e due colleghi (inclusa la corsa sul claim). Gira in CI su Linux e macOS.

## Licenza
MIT.
