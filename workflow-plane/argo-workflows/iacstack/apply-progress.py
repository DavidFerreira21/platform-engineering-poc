"""Mostra sinais de progresso do apply sem copiar a saída nativa para o log."""

import re
import sys

# Reconhecer o prefixo do evento, mas nunca renderizar endereços ou índices.
# Até o nome de um recurso pode conter identificadores definidos pelo consumidor.
ADDRESS = r'(?:[A-Za-z_][A-Za-z0-9_-]*(?:\[(?:[0-9]+|"(?:[^"\\]|\\.)*")\])?\.)*[A-Za-z_][A-Za-z0-9_-]*(?:\[(?:[0-9]+|"(?:[^"\\]|\\.)*")\])?'
START = re.compile(rf"{ADDRESS}: (Creating|Modifying|Destroying)\.\.\.")
DURATION = r"(?=[0-9])(?:[0-9]{1,3}h)?(?:[0-9]{1,2}m)?(?:[0-9]{1,2}s)?"
WAIT = re.compile(rf"{ADDRESS}: Still (creating|modifying|destroying)\.\.\. \[({DURATION}) elapsed\]")
DONE = re.compile(rf"{ADDRESS}: (Creation|Modifications|Destruction) complete after ({DURATION})(?: \[id=.*\])?")
APPLIED = re.compile(
    r"Apply complete! Resources: (?:([0-9]{1,9}) imported, )?"
    r"([0-9]{1,9}) added, ([0-9]{1,9}) changed, ([0-9]{1,9}) destroyed\."
)
DESTROYED = re.compile(r"Destroy complete! Resources: ([0-9]{1,9}) destroyed\.")
ACTIONS = {
    "creating": "Criação",
    "modifying": "Alteração",
    "destroying": "Destruição",
    "Creation": "Criação",
    "Modifications": "Alteração",
    "Destruction": "Destruição",
}


def messages(lines):
    diagnostic = False
    for raw in lines:
        # Terraform quebra linhas por CRLF ou LF; não normalize outros bytes.
        line = raw.rstrip("\r\n")
        if len(line) > 8192:
            continue
        if line == "Acquiring state lock. This may take a few moments...":
            yield "Aguardando o lock do state."
        elif line == "Releasing state lock. This may take a few moments...":
            yield "Liberando o lock do state."
        elif match := START.fullmatch(line):
            yield f"{ACTIONS[match[1].lower()]} de recurso iniciada."
        elif match := WAIT.fullmatch(line):
            yield f"{ACTIONS[match[1]]} de recurso em andamento ({match[2]})."
        elif match := DONE.fullmatch(line):
            yield f"{ACTIONS[match[1]]} de recurso concluída em {match[2]}."
        elif match := APPLIED.fullmatch(line):
            imported, added, changed, destroyed = (int(item or 0) for item in match.groups())
            summary = f"{added} criados, {changed} alterados, {destroyed} destruídos"
            yield f"Resumo do apply: {summary}" + (f", {imported} importados." if imported else ".")
        elif match := DESTROYED.fullmatch(line):
            yield f"Resumo do destroy: {int(match[1])} destruídos."
        elif line.startswith("Error:") and not diagnostic:
            diagnostic = True
            yield "O Terraform/OpenTofu reportou um erro. A saída bruta não é exibida."


def main():
    lines = (line.decode("utf-8", errors="replace") for line in sys.stdin.buffer)
    for message in messages(lines):
        print(message, flush=True)


if __name__ == "__main__":
    main()
