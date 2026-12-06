#!/usr/bin/env bash
# Collaudo end-to-end con un remoto locale e due "colleghi". Uso: bash tests/test.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PASS=0; FAILN=0
# timeout non esiste su macOS: usa gtimeout se c'è, altrimenti esegue senza limite
if command -v timeout >/dev/null; then TO="timeout 30"; elif command -v gtimeout >/dev/null; then TO="gtimeout 30"; else TO=""; fi
t() { local name="$1"; shift; if $TO "$@" >"$T/out" 2>&1; then PASS=$((PASS+1)); echo "  ok   $name"; else FAILN=$((FAILN+1)); echo "  FAIL $name"; sed 's/^/       /' "$T/out" | tail -8; fi; }
nt() { local name="$1"; shift; if $TO "$@" >"$T/out" 2>&1; then FAILN=$((FAILN+1)); echo "  FAIL $name (doveva fallire)"; else PASS=$((PASS+1)); echo "  ok   $name"; fi; }
g() { git -C "$1" "${@:2}"; }

git init -q --bare "$T/remote.git"
git clone -q "$T/remote.git" "$T/alice" 2>/dev/null; git clone -q "$T/remote.git" "$T/bob" 2>/dev/null
for p in alice bob; do g "$T/$p" config user.name "$p"; g "$T/$p" config user.email "$p@x.it"; g "$T/$p" config init.defaultBranch develop; done
A="$T/alice"; L="$T/bob"
g $A switch -q -c develop; echo "# demo" > $A/README.md; g $A add -A; g $A commit -qm init; g $A push -q -u origin develop 2>/dev/null

echo "Installazione"
t "install generic"        bash "$HERE/install.sh" "$A"
t "install idempotente"    bash "$HERE/install.sh" "$A"
t "task.sh eseguibile"     test -x "$A/tools/task.sh"
t "hook attivi"            test "$(g $A config core.hooksPath)" = tools/hooks
g $A add -A; g $A commit -qm "chore: taskflow"; g $A push -q
g $L pull -q origin develop; g $L switch -q develop 2>/dev/null; g $L branch -q --set-upstream-to=origin/develop develop 2>/dev/null
( cd $L && bash tools/task.sh install-hooks >/dev/null )

echo "Spec e task"
cd $A
t "new-spec"               bash tools/task.sh new-spec "Prima spec"
t "new-task 1"             bash tools/task.sh new-task SPEC-000 "Primo"
t "new-task 2 (dipende)"   bash tools/task.sh new-task SPEC-000 "Secondo" --depends T-000-01
t "new-task 3"             bash tools/task.sh new-task SPEC-000 "Terzo"
nt "new-task con dipendenza inesistente" bash tools/task.sh new-task SPEC-000 "X" --depends T-000-99
rm -f tasks/SPEC-000/T-000-04-*.md
t "check"                  bash tools/task.sh check
nt "freeze con file nuovi non committati si ferma" bash tools/task.sh freeze SPEC-000
g $A add -A; g $A commit -qm "spec draft"; g $A push -q
t "freeze"                 bash tools/task.sh freeze SPEC-000
nt "spec congelata non modificabile (hook)" bash -c "cd $A && echo x >> specs/SPEC-000-*.md && git add -A && git commit -qm hack"
g $A reset -q --hard origin/develop

echo "Prenotazione"
cd $A; t "claim T-000-01 (Alice)" bash tools/task.sh claim T-000-01
g $L pull -q origin develop 2>/dev/null
cd $L; nt "claim T-000-01 (Bob) bloccato" bash tools/task.sh claim T-000-01
cd $L; nt "claim T-000-02 bloccato da dipendenza" bash tools/task.sh claim T-000-02
cd $L; t "claim T-000-03 (Bob)" bash tools/task.sh claim T-000-03
HEAD_PRIMA="$(git -C $T/remote.git rev-parse develop)"
cd $L; nt "finish sul task di un altro bloccato" bash tools/task.sh finish T-000-01
t "develop remoto intatto" test "$(git -C $T/remote.git rev-parse develop)" = "$HEAD_PRIMA"
cd $L; nt "pause sul task di un altro bloccato" bash tools/task.sh pause T-000-01 "prova"

echo "Chiusura"
cd $A; echo "lavoro" > feature.txt
t "ramo task corrente"     test "$(g $A rev-parse --abbrev-ref HEAD)" = task/T-000-01-primo
t "finish"                 bash tools/task.sh finish
t "sono su develop"        test "$(g $A rev-parse --abbrev-ref HEAD)" = develop
t "feature su develop remoto" bash -c "git -C $T/remote.git show develop:feature.txt"
t "T-000-01 done"          bash -c "bash $A/tools/task.sh list | grep -q 'T-000-01 *done'"
t "ramo remoto cancellato" bash -c "! git -C $T/remote.git rev-parse -q --verify refs/heads/task/T-000-01-primo"

echo "Sospensione e ripresa"
cd $L; echo "wip" > wip.txt
t "pause"                  bash tools/task.sh pause "mi fermo"
t "T-000-03 suspended"     bash -c "bash $L/tools/task.sh list | grep -q 'T-000-03 *suspended'"
t "ramo WIP pushato"       bash -c "git -C $T/remote.git show task/T-000-03-terzo:wip.txt"
g $A pull -q origin develop 2>/dev/null
cd $A; t "Alice riprende T-000-03" bash tools/task.sh claim T-000-03
t "ritrova il lavoro di Bob" test -f $A/wip.txt
t "pause senza motivo fallisce" bash -c "! bash $A/tools/task.sh pause"
t "finish"                 bash tools/task.sh finish
cd $A; t "claim T-000-02 ora libero" bash tools/task.sh claim T-000-02
t "finish ultimo task"     bash tools/task.sh finish
t "spec passa a done"      bash -c "bash $A/tools/task.sh list | grep -q 'SPEC-000 *done'"

echo "Corsa: due colleghi prenotano insieme lo stesso task"
cd $A; g $A pull -q origin develop 2>/dev/null
bash tools/task.sh new-spec "Corsa" >/dev/null; bash tools/task.sh new-task SPEC-001 "Contesa" >/dev/null
g $A add -A; g $A commit -qm "spec corsa"; g $A push -q; bash tools/task.sh freeze SPEC-001 >/dev/null
g $L pull -q origin develop 2>/dev/null
( cd $A && bash tools/task.sh claim T-001-01 --no-branch >"$T/ra" 2>&1; echo $? >"$T/ra.rc" ) &
( cd $L && bash tools/task.sh claim T-001-01 --no-branch >"$T/rl" 2>&1; echo $? >"$T/rl.rc" ) &
wait
t "un solo vincitore" bash -c "[ \$(( \$(cat $T/ra.rc) + \$(cat $T/rl.rc) )) -eq 1 ]"
t "il perdente vede chi l'ha preso" bash -c "grep -q 'già prenotato' $T/ra $T/rl"
g $A pull -q origin develop 2>/dev/null
t "owner unico su develop" bash -c "bash $A/tools/task.sh list | grep -c 'T-001-01 *in-progress' | grep -qx 1"

echo "Modalità locale: due agenti nella stessa cartella, niente push"
W="$T/local"; git clone -q "$T/remote.git" "$W" 2>/dev/null; g $W config user.name andrea; g $W config user.email a@x.it
g $W switch -q develop 2>/dev/null || g $W switch -q -c develop origin/develop
( cd $W && bash tools/task.sh install-hooks >/dev/null )
sed -i.bak -e 's/^PUSH=.*/PUSH=0/' -e 's/^BRANCHES=.*/BRANCHES=0/' $W/.taskflow; rm -f $W/.taskflow.bak
grep -q '^PUSH=0' $W/.taskflow || printf 'PUSH=0\nBRANCHES=0\n' >> $W/.taskflow
g $W add .taskflow; g $W commit -qm "modalità locale"
REMOTE_PRIMA="$(git -C $T/remote.git rev-parse develop)"
cd $W
bash tools/task.sh new-spec "Locale" >/dev/null; bash tools/task.sh new-task SPEC-002 "Uno" >/dev/null; bash tools/task.sh new-task SPEC-002 "Due" >/dev/null
g $W add specs tasks; g $W commit -qm "spec locale"
t "freeze locale"          bash tools/task.sh freeze SPEC-002
( cd $W && TASKFLOW_ME=agente-a bash tools/task.sh claim T-002-01 >"$T/la" 2>&1; echo $? >"$T/la.rc" ) &
( cd $W && TASKFLOW_ME=agente-b bash tools/task.sh claim T-002-01 >"$T/lb" 2>&1; echo $? >"$T/lb.rc" ) &
wait
t "locale: un solo vincitore" bash -c '
  a="$(cat "$1/la.rc")"; b="$(cat "$1/lb.rc")"
  [ "$a:$b" = 0:1 ] || [ "$a:$b" = 1:0 ] || { printf "Codici di uscita: %s %s\n" "$a" "$b"; cat "$1/la" "$1/lb"; exit 1; }
' _ "$T"
t "locale: il perdente vede chi l'ha preso" bash -c '
  grep -q "già prenotato" "$1/la" "$1/lb" || { cat "$1/la" "$1/lb"; exit 1; }
' _ "$T"
t "locale: nessun lock appeso" test ! -d $W/.git/taskflow.lock
t "locale: niente ramo, resto su develop" test "$(g $W rev-parse --abbrev-ref HEAD)" = develop
if [ "$(cat $T/la.rc)" = 0 ]; then VINCE=agente-a; PERDE=agente-b; else VINCE=agente-b; PERDE=agente-a; fi
echo "mio" > $W/mio.txt; echo "dell'altro agente" > $W/altrui.txt
nt "locale: finish sul task di un altro bloccato" env TASKFLOW_ME=$PERDE bash tools/task.sh finish T-002-01 -- mio.txt
t "locale: finish -- file" env TASKFLOW_ME=$VINCE bash tools/task.sh finish T-002-01 -- mio.txt
t "locale: committato solo il mio file" bash -c "git -C $W show develop:mio.txt >/dev/null && ! git -C $W show develop:altrui.txt 2>/dev/null"
t "locale: file altrui intatto e non tracciato" bash -c "test -f $W/altrui.txt && git -C $W status --short | grep -q '?? altrui.txt'"
t "locale: T-002-01 done" bash -c "bash $W/tools/task.sh list | grep -q 'T-002-01 *done'"
echo "- [x] spunta in corso" >> $W/tasks/SPEC-002/T-002-01-*.md
t "locale: claim T-002-02 con un task file altrui modificato" env TASKFLOW_ME=agente-b bash tools/task.sh claim T-002-02
t "locale: il task file altrui resta modificato e non committato" bash -c "git -C $W status --short | grep -q 'T-002-01'"
g $W checkout -q -- tasks/SPEC-002/
echo "wip" > $W/wip2.txt
t "locale: pause -- file (senza id: unico task in corso)" env TASKFLOW_ME=agente-b bash tools/task.sh pause "mi fermo" -- wip2.txt
t "locale: T-002-02 suspended" bash -c "bash $W/tools/task.sh list | grep -q 'T-002-02 *suspended'"
t "locale: develop remoto mai toccato" test "$(git -C $T/remote.git rev-parse develop)" = "$REMOTE_PRIMA"

echo "Stack godot e update"
G="$T/godot"; git init -q "$G"; g $G config user.name g; g $G config user.email g@x.it
t "install godot"          bash "$HERE/install.sh" --stack godot --base main --ci none "$G"
t ".gdignore in specs"     test -f $G/specs/.gdignore
t ".gitignore .godot/"     grep -qx '.godot/' $G/.gitignore
t ".taskflow base=main"    grep -q 'BASE_BRANCH=main' $G/.taskflow
t "update"                 bash "$HERE/install.sh" --update "$G"
L2="$T/loc2"; git init -q "$L2"; g $L2 config user.name l; g $L2 config user.email l@x.it
t "install --local"        bash "$HERE/install.sh" --local --ci none "$L2"
t ".taskflow PUSH=0 BRANCHES=0" bash -c "grep -qx PUSH=0 $L2/.taskflow && grep -qx BRANCHES=0 $L2/.taskflow"
echo
echo "Risultato: $PASS ok, $FAILN falliti"; [ "$FAILN" = 0 ]
