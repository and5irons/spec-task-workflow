# Istruzioni per agenti AI (Claude Code, ecc.)

Progetto Godot 4, GDScript, renderer `gl_compatibility`, target Web + Android + iOS.
Il flusso è in `WORKFLOW.md` ed è vincolante anche per te.

Prima di scrivere codice:
1. `bash tools/task.sh mine` — lavora solo su un task in-progress dell'utente corrente.
   Se non ce n'è, proponi `available` e chiedi quale prenotare; prenota con `claim` solo su conferma.
2. Leggi il task e la sua spec. La spec congelata è il contratto: non modificarla.
   Se un requisito non torna, fermati e proponi una nuova spec `amends:`.
3. Tocca solo i file in "File toccati". Spunta i criteri di accettazione nel file del task sul ramo.
4. Finito: `bash tools/task.sh finish` (commit + push + merge + task done). Ti fermi: `bash tools/task.sh pause "motivo"`.

Mai a mano: campi `status/owner/claimed_at/branch` e il blocco `## Log`. Usa `tools/task.sh`.
Scrivere spec/task: `new-spec` / `new-task`, compilare tutte le sezioni, task atomici (≤ 1 giorno).

Codice: GDScript tipizzato, una scena = uno script omonimo, niente feature che non vadano su Web
(thread, filesystem arbitrario); input sempre sia tastiera/mouse che touch.
