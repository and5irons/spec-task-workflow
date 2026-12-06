#!/usr/bin/env bash
# task.sh — flusso Spec → Freeze → Task con prenotazione via git.
# Funziona su macOS, Linux e Windows (Git Bash). Nessuna dipendenza oltre git/awk/sed.
#
# Il "lock" di un task è un commit pushato sul ramo di integrazione (BASE_BRANCH):
# se due persone prenotano lo stesso task, il secondo push viene rifiutato
# (non fast-forward), lo script riallinea, vede il task già preso e si ferma.
#
# Modalità locale (.taskflow: PUSH=0 BRANCHES=0) — più agenti/persone nella STESSA cartella:
# il lock è un commit locale su BASE_BRANCH, serializzato da un mutex (.git/taskflow.lock);
# niente pull/push automatici (si pusha quando si vuole), niente rami task.
# TASKFLOW_ME=<nome> distingue gli owner quando condividono la stessa identità git.
set -euo pipefail

ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "✗ Non sei in un repository git" >&2; exit 1; }
cd "$ROOT"

BASE_BRANCH=develop; REMOTE=origin; BRANCH_PREFIX=task/; PUSH=1; BRANCHES=1
[ -f .taskflow ] && . ./.taskflow
SPECS_DIR=specs; TASKS_DIR=tasks
SPEC_STATUSES="draft frozen done"
TASK_STATUSES="todo in-progress suspended done"

# ---------- utilità ----------
die()  { echo "✗ $*" >&2; exit 1; }
info() { echo "→ $*"; }
ok()   { echo "✓ $*"; }
now()  { date -u +%Y-%m-%dT%H:%MZ; }
me()   { [ -n "${TASKFLOW_ME:-}" ] && { echo "$TASKFLOW_ME"; return; }; local n; n="$(git config user.name || true)"; [ -n "$n" ] || n="$(git config user.email || true)"; [ -n "$n" ] || die "Configura git user.name"; echo "$n"; }
slug() { echo "$1" | LC_ALL=C tr '[:upper:]' '[:lower:]' | LC_ALL=C sed 's/[^a-z0-9]/-/g; s/--*/-/g; s/^-//; s/-$//' | cut -c1-40; }
esc() { printf '%s' "$1" | sed 's/[\/&|]/\\&/g'; }
in_list() { local x="$1"; shift; for i in $*; do [ "$i" = "$x" ] && return 0; done; return 1; }

# front matter: blocco tra le prime due righe '---'
fm_get() { [ -f "${1:-}" ] || return 0; awk -v k="$2" '/^---[[:space:]]*$/{n++; if(n==2) exit; next} n==1 && index($0,k":")==1 {sub("^"k":[ ]*",""); sub(/[ \r]+$/,""); print; exit}' "$1"; }
fm_set() {
  [ -f "${1:-}" ] || return 1
  local tmp; tmp="$(mktemp)"
  awk -v k="$2" -v v="$3" '/^---[[:space:]]*$/{n++; print; next} n==1 && index($0,k":")==1 {print k": "v; next} {print}' "$1" > "$tmp"
  cat "$tmp" > "$1"; rm -f "$tmp"
}
log_line() { printf -- '- %s — %s — %s\n' "$(now)" "$(me)" "$2" >> "$1"; }

spec_file() { local f; f="$(find "$SPECS_DIR" -maxdepth 1 \( -name "$1-*.md" -o -name "$1.md" \) 2>/dev/null | head -1)"; [ -n "$f" ] || die "Spec $1 non trovata"; echo "$f"; }
task_file() { local f; f="$(find "$TASKS_DIR" -mindepth 2 -maxdepth 2 \( -name "$1-*.md" -o -name "$1.md" \) 2>/dev/null | head -1)"; [ -n "$f" ] || die "Task $1 non trovato"; echo "$f"; }
all_specs() { find "$SPECS_DIR" -maxdepth 1 -name 'SPEC-*.md' 2>/dev/null | sort; }
all_tasks() { find "$TASKS_DIR" -mindepth 2 -maxdepth 2 -name 'T-*.md' 2>/dev/null | sort; }

require_base() {
  local cur; cur="$(git rev-parse --abbrev-ref HEAD)"
  [ "$cur" = "$BASE_BRANCH" ] || die "Operazione da fare su '$BASE_BRANCH' (sei su '$cur').
  Committa/pusha il lavoro sul tuo ramo, poi: git switch $BASE_BRANCH"
  git diff --cached --quiet || die "Hai modifiche in stage: committale o toglile prima."
  # Modalità locale: la cartella è condivisa, un task file modificato da un altro agente (es. spunte) non deve
  # bloccare tutti. Ogni operazione committa solo i propri file (pathspec), quindi basta l'assenza di stage.
  [ "$PUSH" = 0 ] && return 0
  git diff --quiet -- "$SPECS_DIR" "$TASKS_DIR" || die "Modifiche non committate in $SPECS_DIR/ o $TASKS_DIR/: sistemale prima."
  [ -z "$(git ls-files --others --exclude-standard -- "$SPECS_DIR" "$TASKS_DIR")" ] || die "File nuovi non committati in $SPECS_DIR/ o $TASKS_DIR/: committali e pushali prima (i colleghi devono vederli)."
}
sync_base() { [ "$PUSH" = 0 ] && return 0; git pull -q --rebase --autostash "$REMOTE" "$BASE_BRANCH" || die "Pull fallito: risolvi e riprova."; }

# Mutex di cartella: due task.sh nella stessa cartella non modificano spec/task insieme.
LOCKDIR=".git/taskflow.lock"
LOCK_HELD=0
lock() {
  [ "$LOCK_HELD" = 0 ] || return 0
  local i
  for i in $(seq 1 50); do
    if mkdir "$LOCKDIR" 2>/dev/null; then
      LOCK_HELD=1
      # Il mutex appartiene alla shell che esegue il comando, non alle sue sostituzioni.
      trap '[ "$BASH_SUBSHELL" -ne 0 ] || rmdir "$LOCKDIR" 2>/dev/null || true' EXIT
      return 0
    fi
    sleep 0.2
  done
  die "Un'altra operazione task.sh è in corso ($LOCKDIR). Se è rimasta appesa: rmdir $LOCKDIR"
}

# Esegue: sync → $apply (valida+modifica, stampa i file toccati) → commit → push. Ritenta se il push è rifiutato.
# Con PUSH=0: solo $apply → commit locale (il lock è il commit, serializzato dal mutex).
transact() {
  local msg="$1" apply="$2" try files
  lock
  if [ "$PUSH" = 0 ]; then
    files="$($apply)" || exit 1
    # shellcheck disable=SC2086
    git add -- $files
    git commit -q -m "$msg" -- $files
    return 0
  fi
  for try in 1 2 3; do
    sync_base
    files="$($apply)" || exit 1
    # shellcheck disable=SC2086
    git add -- $files
    git commit -q -m "$msg" -- $files
    if git push -q "$REMOTE" "HEAD:$BASE_BRANCH" 2>/dev/null; then return 0; fi
    info "Push rifiutato (qualcuno ha pushato prima di te): riallineo e ricontrollo… ($try/3)"
    git reset -q --keep HEAD~1
  done
  die "Impossibile pushare dopo 3 tentativi."
}

# ---------- comandi ----------
cmd_new_spec() {
  local title="${1:-}"; [ -n "$title" ] || die "Uso: task.sh new-spec \"Titolo\""
  local n last; last="$(all_specs | sed -n 's/.*SPEC-\([0-9]*\).*/\1/p' | sort -n | tail -1)"
  if [ -z "$last" ]; then n=000; else n="$(printf '%03d' $((10#$last + 1)))"; fi
  local f="$SPECS_DIR/SPEC-$n-$(slug "$title").md"
  sed -e "s/{{ID}}/SPEC-$n/g" -e "s/{{TITLE}}/$(esc "$title")/g" -e "s/{{AUTHOR}}/$(esc "$(me)")/g" -e "s/{{DATE}}/$(now)/g" "$SPECS_DIR/_TEMPLATE.md" > "$f"
  mkdir -p "$TASKS_DIR/SPEC-$n"
  ok "Creata $f — compilala, poi aggiungi i task con: task.sh new-task SPEC-$n \"Titolo\""
}

cmd_new_task() {
  local spec="${1:-}" title="${2:-}" deps=""; shift 2 2>/dev/null || die "Uso: task.sh new-task SPEC-NNN \"Titolo\" [--depends T-..,T-..]"
  [ "${1:-}" = "--depends" ] && deps="${2:-}"
  local sf; sf="$(spec_file "$spec")"
  local d; for d in $(echo "$deps" | tr ',' ' '); do task_file "$d" >/dev/null; done
  local st; st="$(fm_get "$sf" status)"
  [ "$st" = "done" ] && die "$spec è chiusa: apri una nuova spec (amends: $spec)."
  [ "$st" = "frozen" ] && info "Attenzione: $spec è congelata. Aggiungi solo task che non cambiano i requisiti."
  local num="${spec#SPEC-}" dir="$TASKS_DIR/$spec" last n
  mkdir -p "$dir"
  last="$(find "$dir" -name "T-$num-*.md" | sed -n "s/.*T-$num-\([0-9][0-9]*\).*/\1/p" | sort -n | tail -1)"
  n="$(printf '%02d' $((10#${last:-0} + 1)))"
  local id="T-$num-$n" f="$dir/T-$num-$n-$(slug "$title").md"
  sed -e "s/{{ID}}/$id/g" -e "s/{{SPEC}}/$spec/g" -e "s/{{TITLE}}/$(esc "$title")/g" -e "s/{{DEPS}}/$deps/g" -e "s/{{DATE}}/$(now)/g" "$TASKS_DIR/_TEMPLATE.md" > "$f"
  ok "Creato $f"
}

_freeze_apply() {
  local sf; sf="$(spec_file "$ID")" || return 1
  [ "$(fm_get "$sf" status)" = "draft" ] || { echo "✗ $ID non è in draft (stato: $(fm_get "$sf" status))" >&2; return 1; }
  [ -n "$(find "$TASKS_DIR/$ID" -name 'T-*.md' 2>/dev/null)" ] || { echo "✗ $ID non ha task: scomponila prima di congelarla" >&2; return 1; }
  fm_set "$sf" status frozen; fm_set "$sf" frozen_at "$(now)"
  echo "$sf"
}
cmd_freeze() { ID="${1:-}"; [ -n "$ID" ] || die "Uso: task.sh freeze SPEC-NNN"; require_base; transact "spec($ID): freeze" _freeze_apply; ok "$ID congelata: i task sono prenotabili."; }

_claim_apply() {
  local tf sf st owner dep; tf="$(task_file "$ID")" || return 1; sf="$(spec_file "$(fm_get "$tf" spec)")" || return 1
  [ "$(fm_get "$sf" status)" = "frozen" ] || { echo "✗ La spec $(fm_get "$tf" spec) non è congelata: niente sviluppo." >&2; return 1; }
  st="$(fm_get "$tf" status)"; owner="$(fm_get "$tf" owner)"
  case "$st" in
    todo|suspended) ;;
    in-progress) echo "✗ $ID è già prenotato da: $owner (dal $(fm_get "$tf" claimed_at))" >&2; return 1 ;;
    *) echo "✗ $ID è in stato '$st'" >&2; return 1 ;;
  esac
  for dep in $(fm_get "$tf" depends_on | tr ',' ' '); do
    [ "$(fm_get "$(task_file "$dep")" status)" = "done" ] || { echo "✗ Dipendenza $dep non completata" >&2; return 1; }
  done
  fm_set "$tf" status in-progress; fm_set "$tf" owner "$(me)"; fm_set "$tf" claimed_at "$(now)"
  fm_set "$tf" branch "$BRANCH_PREFIX$(basename "$tf" .md)"
  log_line "$tf" "claim${st:+ (era $st)}"
  echo "$tf"
}
cmd_claim() {
  ID="${1:-}"; [ -n "$ID" ] || die "Uso: task.sh claim T-NNN-NN [--no-branch]"
  # In locale il controllo dell'indice va serializzato con il commit del collega.
  if [ "$PUSH" = 0 ]; then lock; fi
  require_base; transact "task($ID): claim by $(me)" _claim_apply
  local tf br; tf="$(task_file "$ID")"; br="$(fm_get "$tf" branch)"
  ok "$ID prenotato da $(me)."
  if [ "$BRANCHES" = 1 ] && [ "${2:-}" != "--no-branch" ]; then
    if git ls-remote --exit-code --heads "$REMOTE" "$br" >/dev/null 2>&1; then
      git fetch -q "$REMOTE" "$br" && git switch -q -c "$br" --track "$REMOTE/$br" 2>/dev/null || git switch -q "$br"
      ok "Ripreso il ramo esistente $br (task sospeso in precedenza)."
    else
      git switch -q -c "$br"; ok "Sei sul ramo $br — buon lavoro."
    fi
  fi
}

_release_apply() {
  local tf owner sf all; tf="$(task_file "$ID")" || return 1; owner="$(fm_get "$tf" owner)"
  [ "$(fm_get "$tf" status)" = "in-progress" ] || { echo "✗ $ID non è in-progress" >&2; return 1; }
  [ "$owner" = "$(me)" ] || [ "$FORCE" = 1 ] || { echo "✗ $ID è di $owner. Usa --force solo se concordato." >&2; return 1; }
  if [ "$MODE" = done ]; then
    fm_set "$tf" status done; log_line "$tf" "done"
  else
    fm_set "$tf" status suspended; log_line "$tf" "suspended: $REASON"
  fi
  echo "$tf"
  sf="$(spec_file "$(fm_get "$tf" spec)")" || return 1; all=1
  for t in $(find "$TASKS_DIR/$(fm_get "$tf" spec)" -name 'T-*.md'); do [ "$(fm_get "$t" status)" = done ] || all=0; done
  if [ "$all" = 1 ]; then fm_set "$sf" status done; echo "$sf"; fi
}
cmd_release() {
  ID="${1:-}"; MODE=""; REASON=""; FORCE=0; shift || true
  while [ $# -gt 0 ]; do case "$1" in
    --done) MODE=done ;; --suspend) MODE=suspend; REASON="${2:-}"; shift ;; --force) FORCE=1 ;; esac; shift; done
  [ -n "$ID" ] && [ -n "$MODE" ] || die "Uso: task.sh release T-NNN-NN --done | --suspend \"motivo\" [--force]"
  [ "$MODE" = suspend ] && [ -z "$REASON" ] && die "Indica il motivo della sospensione."
  if [ "$MODE" = suspend ] && [ "$BRANCHES" = 1 ] && [ "$PUSH" = 1 ]; then
    local tf0 br; tf0="$(task_file "$ID")"; br="$(fm_get "$tf0" branch)"
    git ls-remote --exit-code --heads "$REMOTE" "$br" >/dev/null 2>&1 || info "Attenzione: il ramo $br non è su $REMOTE. Pushalo, così chi riprende il task trova il lavoro."
  fi
  require_base; transact "task($ID): $MODE" _release_apply
  ok "$ID rilasciato ($MODE)."
}

cmd_list() {
  local filter="${1:-}" f
  printf '%-10s %-8s %s\n' SPEC STATO TITOLO
  for f in $(all_specs); do printf '%-10s %-8s %s\n' "$(fm_get "$f" id)" "$(fm_get "$f" status)" "$(fm_get "$f" title)"; done
  echo
  printf '%-10s %-12s %-18s %s\n' TASK STATO OWNER TITOLO
  for f in $(all_tasks); do
    local st; st="$(fm_get "$f" status)"
    [ -z "$filter" ] || [ "$filter" = "$st" ] || continue
    printf '%-10s %-12s %-18s %s\n' "$(fm_get "$f" id)" "$st" "$(fm_get "$f" owner)" "$(fm_get "$f" title)"
  done
}
cmd_available() {
  local f
  for f in $(all_tasks); do
    local st sp dep okd=1; st="$(fm_get "$f" status)"; sp="$(fm_get "$f" spec)"
    in_list "$st" "todo suspended" || continue
    [ "$(fm_get "$(spec_file "$sp")" status)" = frozen ] || continue
    for dep in $(fm_get "$f" depends_on | tr ',' ' '); do [ "$(fm_get "$(task_file "$dep")" status)" = done ] || okd=0; done
    [ $okd = 1 ] && printf '%-10s %-10s %s\n' "$(fm_get "$f" id)" "$st" "$(fm_get "$f" title)"
  done
}
cmd_mine() { local f m; m="$(me)"; for f in $(all_tasks); do [ "$(fm_get "$f" owner)" = "$m" ] && [ "$(fm_get "$f" status)" = in-progress ] && echo "$(fm_get "$f" id)  $(fm_get "$f" title)  [$(fm_get "$f" branch)]"; done; return 0; }

# Corpo della spec senza la riga 'status:' e 'frozen_at:' (che possono cambiare dopo il freeze)
spec_frozen_part() { awk '/^---[[:space:]]*$/{n++} n==1 && (/^status:/ || /^frozen_at:/) {next} {sub(/\r$/,""); print}'; }

cmd_check() {
  local err=0 f mode="${1:-}" ref="${2:-}"
  e() { echo "✗ $*" >&2; err=1; }
  local ids=""
  for f in $(all_specs); do
    local id st; id="$(fm_get "$f" id)"; st="$(fm_get "$f" status)"
    case "$(basename "$f")" in "$id"-*|"$id".md) ;; *) e "$f: id '$id' non coerente col nome file";; esac
    in_list "$st" "$SPEC_STATUSES" || e "$f: stato spec non valido '$st'"
    [ "$st" = draft ] || [ -n "$(fm_get "$f" frozen_at)" ] || e "$f: manca frozen_at"
  done
  for f in $(all_tasks); do
    local id st sp; id="$(fm_get "$f" id)"; st="$(fm_get "$f" status)"; sp="$(fm_get "$f" spec)"
    case "$(basename "$f")" in "$id"-*|"$id".md) ;; *) e "$f: id '$id' non coerente col nome file";; esac
    case " $ids " in *" $id "*) e "ID duplicato: $id";; esac; ids="$ids $id"
    in_list "$st" "$TASK_STATUSES" || { e "$f: stato task non valido '$st'"; continue; }
    local spf; spf="$(find "$SPECS_DIR" -maxdepth 1 -name "$sp-*.md" | head -1)"
    [ -n "$spf" ] || { e "$f: spec '$sp' inesistente"; continue; }
    [ "$st" = todo ] || [ "$(fm_get "$spf" status)" != draft ] || e "$id è '$st' ma $sp è ancora draft"
    if [ "$st" = in-progress ]; then [ -n "$(fm_get "$f" owner)" ] && [ -n "$(fm_get "$f" claimed_at)" ] || e "$id in-progress senza owner/claimed_at"; fi
  done
  # Spec congelate: il contenuto non deve cambiare (staged vs HEAD, oppure working tree vs ref)
  if [ "$mode" = --staged ] || [ "$mode" = --against ]; then
    local base="HEAD"; [ "$mode" = --against ] && base="${ref:?Uso: check --against <ref>}"
    local files
    if [ "$mode" = --staged ]; then files="$(git diff --cached --name-only --diff-filter=M -- "$SPECS_DIR")"
    else files="$(git diff --name-only --diff-filter=M "$base"...HEAD -- "$SPECS_DIR")"; fi
    for f in $files; do
      local old new oldst
      old="$(git show "$base:$f" 2>/dev/null)" || continue
      oldst="$(printf '%s\n' "$old" | awk '/^---/{n++;next} n==1&&/^status:/{print $2;exit}')"
      [ "$oldst" = draft ] && continue
      if [ "$mode" = --staged ]; then new="$(git show ":$f")"; else new="$(cat "$f")"; fi
      [ "$(printf '%s\n' "$old" | spec_frozen_part)" = "$(printf '%s\n' "$new" | spec_frozen_part)" ] \
        || e "$f è congelata ($oldst): non si modifica. Crea una nuova spec con 'amends: $(basename "$f" .md | cut -c1-8)'."
    done
  fi
  [ $err = 0 ] && ok "Controlli superati." || exit 1
}

cmd_install_hooks() { git config core.hooksPath tools/hooks; chmod +x tools/hooks/* tools/task.sh 2>/dev/null || true; ok "Hook attivi (core.hooksPath=tools/hooks)."; }

# Id del task dal ramo corrente (task/T-001-03-slug) oppure dal primo argomento.
_cur_task_id() {
  local id="${1:-}"
  [ -n "$id" ] || id="$(git rev-parse --abbrev-ref HEAD | sed -n "s#^${BRANCH_PREFIX}\(T-[0-9]*-[0-9]*\).*#\1#p")"
  if [ -z "$id" ] && [ "$(cmd_mine | wc -l | tr -d ' ')" = 1 ]; then id="$(cmd_mine | cut -d' ' -f1)"; fi
  [ -n "$id" ] || die "Non sono su un ramo task e non hai un solo task in corso: indica l'id (es. T-001-03)."
  echo "$id"
}
# Prima di toccare rami e develop: il task dev'essere in-progress e mio (o --force).
# Lo stato valido è quello su $BASE_BRANCH remoto: sul ramo task il file può essere vecchio.
_assert_mine() {
  local tf="$1" id="$2" st owner tmp; tmp="$(mktemp)"
  if [ "$PUSH" = 0 ]; then cat "$tf" > "$tmp"; else
    git fetch -q "$REMOTE" "$BASE_BRANCH" 2>/dev/null || true
    git show "$REMOTE/$BASE_BRANCH:$tf" > "$tmp" 2>/dev/null || cat "$tf" > "$tmp"
  fi
  st="$(fm_get "$tmp" status)"; owner="$(fm_get "$tmp" owner)"; rm -f "$tmp"
  [ "$st" = in-progress ] || die "$id non è in-progress (stato: $st): niente da chiudere o sospendere."
  [ "$owner" = "$(me)" ] || [ "${FORCE:-0}" = 1 ] || die "$id è di $owner, non tuo. Usa --force solo se concordato."
}
# Committa tutto il lavoro in corso sul ramo task e lo pusha.
_save_branch() {
  local br="$1" msg="$2"
  [ "$(git rev-parse --abbrev-ref HEAD)" = "$br" ] || git switch -q "$br"
  git add -A
  git diff --cached --quiet || git commit -q -m "$msg" || die "Commit fallito (controlla l'output sopra)."
  git push -q -u "$REMOTE" "$br" || die "Push del ramo $br fallito."
}
# Senza rami (BRANCHES=0): committa SOLO i file indicati dopo `--` più il file del task se l'hai modificato
# (spunte dei criteri). Mai `git add -A`: la cartella può essere condivisa con altri agenti.
_commit_own() {
  local msg="$1" tf="$2"; shift 2
  local files=("$@")
  git diff --quiet -- "$tf" || files+=("$tf")
  [ ${#files[@]} -gt 0 ] || return 0
  git add -- "${files[@]}"
  git diff --cached --quiet -- "${files[@]}" || git commit -q -m "$msg" -- "${files[@]}" || die "Commit fallito (controlla l'output sopra)."
}
_finish_local() {
  local id="$1" tf title; shift
  tf="$(task_file "$id")"; title="$(fm_get "$tf" title)"
  [ "$(git rev-parse --abbrev-ref HEAD)" = "$BASE_BRANCH" ] || die "Senza rami si lavora su '$BASE_BRANCH'."
  _assert_mine "$tf" "$id"
  _commit_own "$id: $title" "$tf" "$@"
  ID="$id"; MODE=done; REASON=""
  require_base; transact "task($id): done" _release_apply
  ok "$id chiuso${*:+ (committati: $*)}.$([ "$PUSH" = 0 ] && echo ' Pusha quando vuoi.')"
}
_pause_local() {
  local id="$1" reason="$2" tf; shift 2
  tf="$(task_file "$id")"
  [ "$(git rev-parse --abbrev-ref HEAD)" = "$BASE_BRANCH" ] || die "Senza rami si lavora su '$BASE_BRANCH'."
  _assert_mine "$tf" "$id"
  _commit_own "$id: WIP ($reason)" "$tf" "$@"
  ID="$id"; MODE=suspend; REASON="$reason"
  require_base; transact "task($id): suspend" _release_apply
  ok "$id sospeso${*:+ (committati: $*)}."
}

# UN SOLO COMANDO per chiudere: commit + push ramo + merge su develop + push + task done.
# Senza rami: finish [T-NNN-NN] [--force] [-- file…]  → commit dei file indicati + task done.
cmd_finish() {
  local id="" tf br title try a; FORCE=0
  local files=() rest=0
  for a in "$@"; do
    if [ "$rest" = 1 ]; then files+=("$a"); continue; fi
    case "$a" in --) rest=1 ;; --force) FORCE=1 ;; *) id="$a" ;; esac
  done
  if [ "$BRANCHES" = 0 ]; then id="$(_cur_task_id "$id")"; _finish_local "$id" ${files[@]+"${files[@]}"}; return; fi
  id="$(_cur_task_id "$id")"; tf="$(task_file "$id")"; br="$(fm_get "$tf" branch)"
  _assert_mine "$tf" "$id"
  [ -n "$br" ] || die "$id non ha un ramo registrato."
  title="$(fm_get "$tf" title)"
  info "Salvo e pusho ${br}..."; _save_branch "$br" "$id: $title"
  git fetch -q "$REMOTE" "$BASE_BRANCH"
  git switch -q "$BASE_BRANCH"; sync_base
  for try in 1 2 3; do
    git merge -q --no-ff -m "Merge $id: $title" "$br" || { git merge --abort 2>/dev/null; git switch -q "$br"; die "Conflitto nel merge con $BASE_BRANCH: sul ramo $br esegui 'git merge $BASE_BRANCH', risolvi, poi rilancia finish."; }
    git push -q "$REMOTE" "$BASE_BRANCH" 2>/dev/null && break
    [ "$try" = 3 ] && die "Push su $BASE_BRANCH non riuscito."
    info "Push rifiutato: riallineo… ($try/3)"; git reset -q --hard "$REMOTE/$BASE_BRANCH"; sync_base
  done
  ID="$id"; MODE=done; REASON=""
  transact "task($id): done" _release_apply
  git push -q "$REMOTE" --delete "$br" 2>/dev/null || true; git branch -q -D "$br" 2>/dev/null || true
  ok "$id chiuso: mergiato su $BASE_BRANCH e pushato. Sei su $BASE_BRANCH."
  info "Prossimo: task.sh available  →  task.sh claim T-NNN-NN"
}
# Sospende: salva+pusha il ramo e libera il task.
cmd_pause() {
  local id="" reason="" br tf a; FORCE=0
  local files=() rest=0
  for a in "$@"; do
    if [ "$rest" = 1 ]; then files+=("$a"); continue; fi
    case "$a" in --) rest=1 ;; --force) FORCE=1 ;; T-[0-9]*-[0-9]*) [ -z "$id" ] && id="$a" || reason="$a" ;; *) reason="$a" ;; esac
  done
  [ -n "$reason" ] || die "Uso: task.sh pause [T-NNN-NN] \"motivo\" [--force] [-- file…]"
  if [ "$BRANCHES" = 0 ]; then id="$(_cur_task_id "$id")"; _pause_local "$id" "$reason" ${files[@]+"${files[@]}"}; return; fi
  id="$(_cur_task_id "$id")"; tf="$(task_file "$id")"; br="$(fm_get "$tf" branch)"
  _assert_mine "$tf" "$id"
  [ -n "$br" ] || die "$id non ha un ramo registrato."
  _save_branch "$br" "$id: WIP ($reason)"
  git switch -q "$BASE_BRANCH"; sync_base
  ID="$id"; MODE=suspend; REASON="$reason"
  transact "task($id): suspend" _release_apply
  ok "$id sospeso, ramo $br salvato. Sei su $BASE_BRANCH."
}

usage() { cat <<EOF
Uso: tools/task.sh <comando>

  new-spec "Titolo"                     crea specs/SPEC-NNN-*.md (draft)
  new-task SPEC-NNN "Titolo" [--depends T-..,T-..]
  freeze SPEC-NNN                       congela la spec (commit su $BASE_BRANCH; push se PUSH=1)
  available                             task prenotabili adesso
  claim T-NNN-NN [--no-branch]          prenota (commit = lock; push e ramo ${BRANCH_PREFIX}… se PUSH/BRANCHES=1)
  finish [T-NNN-NN] [--force]           CHIUDI TUTTO: commit+push, merge su $BASE_BRANCH, push, task done
  finish [T-NNN-NN] -- file…            (BRANCHES=0) committa solo quei file + spunte del task, task done
  pause [T-NNN-NN] "motivo" [--force]   sospendi: salva+pusha il ramo e libera il task
  pause [T-NNN-NN] "motivo" -- file…    (BRANCHES=0) committa quei file come WIP e libera il task
  release T-NNN-NN --done               (basso livello) chiude il task (dopo il merge su $BASE_BRANCH)
  release T-NNN-NN --suspend "motivo"   libera il task, il ramo resta per chi riprende
  list [stato]  |  mine                 panoramica / i miei task
  check [--staged | --against <ref>]    validazioni (hook e CI)
  install-hooks                         attiva il pre-commit del repo

Modalità (.taskflow): PUSH=$PUSH BRANCHES=$BRANCHES   owner: \$TASKFLOW_ME oppure git user.name
EOF
}

cmd="${1:-help}"; shift || true
case "$cmd" in
  new-spec) cmd_new_spec "$@";; new-task) cmd_new_task "$@";; freeze) cmd_freeze "$@";;
  claim) cmd_claim "$@";; finish) cmd_finish "$@";; pause) cmd_pause "$@";; release) cmd_release "$@";; list) cmd_list "$@";; available) cmd_available;;
  mine) cmd_mine;; check) cmd_check "$@";; install-hooks) cmd_install_hooks;; *) usage;;
esac
