#!/usr/bin/env python3
"""Validação leve de links Markdown locais, âncoras e cercas de código."""
from collections import Counter
from functools import lru_cache
from pathlib import Path
from urllib.parse import unquote
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
LINK = re.compile(r"\]\(([^)]+)\)")
HEAD = re.compile(r"^#{1,6}\s+(.+?)\s*#*\s*$")
FENCE = re.compile(r"^ {0,3}(`{3,}|~{3,})(.*)$")
SKIP = ("https://", "http://", "mailto:")
problems = []
checked = 0
anchors_checked = 0


def slug(text):
    """Slug aproximado de cabeçalhos GitHub Markdown, preservando acentos."""
    text = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", text)
    text = re.sub(r"<[^>]*>", "", text)
    text = re.sub(r"[" + chr(96) + r"*_~]", "", text)
    text = text.lower().strip()
    text = re.sub(r"[^\w\s-]", "", text, flags=re.UNICODE)
    return re.sub(r"\s", "-", text)


def markdown_prose(text):
    """Retorna o texto fora de blocos e a linha de uma cerca não fechada."""
    prose = []
    opened = None
    for number, line in enumerate(text.splitlines(), 1):
        fence = FENCE.match(line)
        if opened:
            if fence and fence[1][0] == opened[0] and len(fence[1]) >= opened[1] and not fence[2].strip():
                opened = None
        elif fence and (fence[1][0] != "`" or "`" not in fence[2]):
            opened = (fence[1][0], len(fence[1]), number)
        else:
            prose.append(line)
    return prose, None if not opened else opened[2]


@lru_cache(maxsize=None)
def headings(path):
    anchors = set()
    duplicates = Counter()
    for line in markdown_prose(path.read_text(encoding="utf-8"))[0]:
        match = HEAD.match(line)
        if match:
            base = slug(match.group(1))
            suffix = duplicates[base]
            anchors.add(f"{base}-{suffix}" if suffix else base)
            duplicates[base] += 1
    return anchors


for doc in sorted(ROOT.rglob("*.md")):
    if any(part in {".git", ".terraform", "node_modules", ".yarn"} for part in doc.parts):
        continue
    prose, unclosed_fence = markdown_prose(doc.read_text(encoding="utf-8"))
    if unclosed_fence:
        problems.append(f"{doc.relative_to(ROOT)}:{unclosed_fence}: cerca de código sem fechamento")
    for raw in LINK.findall("\n".join(prose)):
        if raw.startswith(SKIP):
            continue
        target, sep, anchor = raw.partition("#")
        if target.startswith("/") or "://" in target:
            continue
        resolved = (doc.parent / unquote(target)).resolve() if target else doc.resolve()
        checked += 1
        if not resolved.is_relative_to(ROOT.resolve()) or not resolved.is_file():
            problems.append(f"{doc.relative_to(ROOT)}: destino não encontrado: {raw}")
            continue
        if sep and anchor and resolved.suffix.lower() == ".md":
            anchors_checked += 1
            if unquote(anchor) not in headings(resolved):
                problems.append(f"{doc.relative_to(ROOT)}: âncora não encontrada: {raw}")

for issue in problems:
    print("ERRO:", issue)
print(f"Documentos verificados; {checked} links internos e {anchors_checked} âncoras conferidos.")
if problems:
    sys.exit(1)
