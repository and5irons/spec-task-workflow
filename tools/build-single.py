#!/usr/bin/env python3
"""Genera dist/SKILL.single.md: la skill in un file solo, con dentro tutti i file da creare.
Serve per caricarla sull'account Claude, dove la cartella della skill non è su disco.
Uso: python3 tools/build-single.py"""
import io, os, re
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
rd = lambda p: io.open(os.path.join(R, p), encoding="utf-8").read().rstrip("\n")
skill = rd("SKILL.md")
skill = skill.replace(
    "   Se la skill non ha i file su disco, clona il repo della skill e usa il suo `install.sh`.",
    "   Se la skill non ha i file su disco (es. sull'account Claude), crea **identici** i file della sezione\n"
    "   \"File da creare\" qui sotto, `chmod +x tools/task.sh tools/hooks/pre-commit`, e per Godot aggiungi\n"
    "   `.gdignore` vuoto in `specs/`, `tasks/`, `tools/` e `.godot/` nel `.gitignore`. Poi `bash tools/task.sh install-hooks`.")
FILES = [
    (".taskflow", "scaffold/common/.taskflow", "bash"),
    ("tools/task.sh", "scaffold/common/tools/task.sh", "bash"),
    ("tools/hooks/pre-commit", "scaffold/common/tools/hooks/pre-commit", "bash"),
    ("specs/_TEMPLATE.md (generico)", "scaffold/common/specs/_TEMPLATE.md", "markdown"),
    ("tasks/_TEMPLATE.md (generico)", "scaffold/common/tasks/_TEMPLATE.md", "markdown"),
    ("specs/_TEMPLATE.md (Godot)", "scaffold/stacks/godot/specs/_TEMPLATE.md", "markdown"),
    ("tasks/_TEMPLATE.md (Godot)", "scaffold/stacks/godot/tasks/_TEMPLATE.md", "markdown"),
    ("CI GitHub — .github/workflows/taskflow.yml", "scaffold/ci/github/.github/workflows/taskflow.yml", "yaml"),
    ("CI GitLab — .gitlab-ci.yml", "scaffold/ci/gitlab/.gitlab-ci.yml", "yaml"),
    ("WORKFLOW.md", "scaffold/common/WORKFLOW.md", "markdown"),
    ("CLAUDE.md (generico)", "scaffold/stacks/generic/CLAUDE.md", "markdown"),
    ("CLAUDE.md (Godot)", "scaffold/stacks/godot/CLAUDE.md", "markdown"),
]
out = [skill, "", "## File da creare", "", "Versione " + rd("VERSION") + ". Copia esatta della cartella `scaffold/`: non modificare questa sezione a mano, rigenerala con `tools/build-single.py`.", ""]
for title, path, lang in FILES:
    body = rd(path)
    fence = "~~~~" if "```" in body else "```"
    out += ["### `%s`" % title, fence + lang, body, fence, ""]
os.makedirs(os.path.join(R, "dist"), exist_ok=True)
io.open(os.path.join(R, "dist/SKILL.single.md"), "w", encoding="utf-8").write("\n".join(out))
print("dist/SKILL.single.md:", len(out), "blocchi")
