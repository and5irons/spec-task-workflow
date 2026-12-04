#!/usr/bin/env bash
# install.sh — installa il flusso Spec → Freeze → Task in un repository git.
#
#   ./install.sh [opzioni] [cartella-del-progetto]      (default: cartella corrente)
#
#   --stack godot|generic    template e CLAUDE.md adatti al progetto (default: generic)
#   --base  <ramo>           ramo di integrazione (default: develop)
#   --ci    github|gitlab|none   workflow di controllo (default: github)
#   --local                  modalità locale: più agenti nella stessa cartella (PUSH=0 BRANCHES=0)
#   --update                 aggiorna solo tools/ e WORKFLOW.md (mantiene specs, tasks, .taskflow, CLAUDE.md)
#   --force                  sovrascrive anche i file già presenti
#
# Non fa commit e non fa push: li fai tu. Compatibile con bash 3.2 (macOS).
set -euo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)/scaffold"
STACK=generic; BASE=develop; CI=github; UPDATE=0; FORCE=0; LOCAL=0; TARGET=""

while [ $# -gt 0 ]; do
  case "$1" in
    --stack) STACK="${2:-}"; shift ;;
    --base)  BASE="${2:-}"; shift ;;
    --ci)    CI="${2:-}"; shift ;;
    --update) UPDATE=1 ;;
    --local) LOCAL=1 ;;
    --force) FORCE=1 ;;
    -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
    -*) echo "✗ Opzione sconosciuta: $1" >&2; exit 1 ;;
    *) TARGET="$1" ;;
  esac
  shift
done

die() { echo "✗ $*" >&2; exit 1; }
ok()  { echo "✓ $*"; }
info(){ echo "→ $*"; }

case "$STACK" in godot|generic) ;; *) die "--stack: godot oppure generic" ;; esac
case "$CI" in github|gitlab|none) ;; *) die "--ci: github, gitlab oppure none" ;; esac
[ -d "$SRC" ] || die "Cartella scaffold/ non trovata accanto a install.sh"

TARGET="${TARGET:-$PWD}"
[ -d "$TARGET" ] || die "Cartella inesistente: $TARGET"
TARGET="$(cd "$TARGET" && pwd)"
git -C "$TARGET" rev-parse --show-toplevel >/dev/null 2>&1 || die "$TARGET non è un repository git (esegui prima: git init)"
ROOT="$(git -C "$TARGET" rev-parse --show-toplevel)"
cd "$ROOT"

# copia un file; non sovrascrive se esiste (salvo --force o $3=always)
put() { # put <origine> <destinazione-relativa> [always]
  local from="$1" to="$2" mode="${3:-}"
  mkdir -p "$(dirname "$to")"
  if [ -e "$to" ] && [ "$FORCE" = 0 ] && [ "$mode" != always ]; then
    info "Esiste già, lo lascio: $to"; return 0
  fi
  cp -f "$from" "$to"; chmod u+w "$to"; ok "$to"
}

# --- 1. strumenti (sempre aggiornati: sono il motore, non contenuto del progetto)
put "$SRC/common/tools/task.sh" tools/task.sh always
put "$SRC/common/tools/hooks/pre-commit" tools/hooks/pre-commit always
put "$SRC/common/WORKFLOW.md" WORKFLOW.md "$([ "$UPDATE" = 1 ] && echo always)"
chmod +x tools/task.sh tools/hooks/pre-commit

if [ "$UPDATE" = 1 ]; then
  bash tools/task.sh check || true
  ok "Aggiornato. Controlla con: git diff tools/ WORKFLOW.md"
  exit 0
fi

# --- 2. configurazione
if [ ! -e .taskflow ] || [ "$FORCE" = 1 ]; then
  P=1; [ "$LOCAL" = 1 ] && P=0
  sed -e "s/^BASE_BRANCH=.*/BASE_BRANCH=$BASE/" -e "s/^PUSH=.*/PUSH=$P/" -e "s/^BRANCHES=.*/BRANCHES=$P/" "$SRC/common/.taskflow" > .taskflow
  ok ".taskflow (base: $BASE$([ "$LOCAL" = 1 ] && echo ', modalità locale'))"
else
  info "Esiste già, lo lascio: .taskflow"
fi

# --- 3. template (quelli dello stack se non generico)
if [ "$STACK" = generic ]; then
  put "$SRC/common/specs/_TEMPLATE.md" specs/_TEMPLATE.md
  put "$SRC/common/tasks/_TEMPLATE.md" tasks/_TEMPLATE.md
else
  put "$SRC/stacks/$STACK/specs/_TEMPLATE.md" specs/_TEMPLATE.md
  put "$SRC/stacks/$STACK/tasks/_TEMPLATE.md" tasks/_TEMPLATE.md
fi

# --- 4. CI
case "$CI" in
  github) put "$SRC/ci/github/.github/workflows/taskflow.yml" .github/workflows/taskflow.yml ;;
  gitlab) put "$SRC/ci/gitlab/.gitlab-ci.yml" .gitlab-ci.yml ;;
esac
if [ "$CI" = github ] && [ -f .github/workflows/taskflow.yml ] && [ "$BASE" != develop ]; then
  sed -i.bak "s/\[develop, main\]/[$BASE, main]/" .github/workflows/taskflow.yml && rm -f .github/workflows/taskflow.yml.bak
fi

# --- 5. CLAUDE.md (se esiste, aggiunge la sezione una sola volta)
MARK="<!-- taskflow -->"
if [ -f CLAUDE.md ] && ! grep -q "$MARK" CLAUDE.md; then
  { echo; echo "$MARK"; cat "$SRC/stacks/$STACK/CLAUDE.md"; } >> CLAUDE.md; ok "CLAUDE.md (sezione aggiunta)"
elif [ ! -f CLAUDE.md ]; then
  { echo "$MARK"; cat "$SRC/stacks/$STACK/CLAUDE.md"; } > CLAUDE.md; ok "CLAUDE.md"
else
  info "CLAUDE.md contiene già la sezione del flusso"
fi

# --- 6. .gitattributes: fine riga LF per gli script (team misto Windows/Mac/Linux)
touch .gitattributes
for line in '*.sh text eol=lf' 'tools/hooks/* text eol=lf'; do
  grep -qxF "$line" .gitattributes || { echo "$line" >> .gitattributes; ok ".gitattributes: $line"; }
done

# --- 7. cartelle e extra di stack
mkdir -p specs tasks
[ -e tasks/.gitkeep ] || touch tasks/.gitkeep
if [ "$STACK" = godot ]; then
  for d in specs tasks tools; do [ -e "$d/.gdignore" ] || { touch "$d/.gdignore"; ok "$d/.gdignore"; }; done
  touch .gitignore
  grep -qxF '.godot/' .gitignore || { echo '.godot/' >> .gitignore; ok ".gitignore: .godot/"; }
fi

# --- 8. hook e verifica
git config core.hooksPath tools/hooks; ok "Hook attivi (core.hooksPath=tools/hooks)"
bash tools/task.sh check

echo
if ! git rev-parse --verify -q "$BASE" >/dev/null 2>&1 && ! git rev-parse --verify -q "origin/$BASE" >/dev/null 2>&1; then
  info "Il ramo '$BASE' non esiste ancora: crealo e pushalo (git switch -c $BASE && git push -u origin $BASE)."
fi
cat <<EOF
Fatto. Prossimi passi (nessun commit è stato fatto):
  1. git add -A && git commit -m "chore: flusso spec/task" && git push
  2. bash tools/task.sh new-spec "Titolo"      → compila la spec, poi new-task, poi freeze
  3. ogni collega, una volta per clone:  bash tools/task.sh install-hooks
EOF
