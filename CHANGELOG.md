# Changelog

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
