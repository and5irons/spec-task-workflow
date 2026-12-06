# Changelog

## Non rilasciato

- La prenotazione locale controlla l'indice Git dopo aver acquisito il mutex, così attende il commit della prenotazione concorrente prima di leggere lo stato.

## 1.2.0
- **Modalità locale** per più agenti nella stessa cartella (`.taskflow`: `PUSH=0`, `BRANCHES=0`; installer `--local`):
  `freeze`/`claim`/`finish`/`pause`/`release` fanno solo commit locali, serializzati da un mutex `.git/taskflow.lock`
  (due claim contemporanei: uno solo vince). Niente push automatici → niente pipeline a ogni prenotazione; si pusha quando si vuole.
- Senza rami: `finish T-NNN-NN -- file…` e `pause T-NNN-NN "motivo" -- file…` committano **solo** i file indicati
  (più le spunte nel file del task), mai `git add -A`.
- `TASKFLOW_ME`: nome owner per agente, anche con la stessa identità git.
- `finish`/`pause` senza id: se non sei su un ramo task usa il tuo unico task in corso.
- Modalità locale: un task file modificato da un altro agente (es. spunte in corso) non blocca più `freeze`/`claim`/`finish`.
- CI GitLab: `alpine/git` con entrypoint vuoto e `safe.directory` (prima il job non eseguiva lo script).

## 1.1.0
- `finish` e `pause` controllano **prima** di toccare rami e develop che il task sia in-progress e tuo,
  leggendo lo stato da develop remoto (sul ramo task il file può essere vecchio, es. task ripreso da un collega).
  Prima il merge veniva pushato e lo script si fermava solo dopo. `--force` per i casi concordati.
- `new-task --depends` rifiuta id inesistenti subito, non al `claim`.
- Test: i casi lanciati in subshell ora contano nel totale (prima un loro fallimento non faceva fallire la suite).

## 1.0.0
- Flusso Spec → Freeze → Task con prenotazione via git (il lock è un commit pushato).
- Comandi: `new-spec`, `new-task`, `freeze`, `available`, `claim`, `finish`, `pause`, `release`, `list`, `mine`, `check`, `install-hooks`.
- `finish`: commit + push del ramo + merge su develop + push + task done, in un solo comando.
- `pause`: salva e pusha il ramo, libera il task.
- `install.sh`: installazione in un repo (stack `generic` o `godot`, CI GitHub o GitLab), con `--update`.
- Compatibile con bash 3.2 (macOS), Linux, Git Bash su Windows.
- Collaudo end-to-end in `tests/test.sh` (remoto locale, due colleghi, corsa sul claim).
