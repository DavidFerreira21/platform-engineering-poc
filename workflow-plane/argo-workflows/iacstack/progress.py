"""Transmite o progresso nativo sem publicar state, IDs ou a saída de provisioners."""
import re
import sys

# Os índices de for_each podem conter dados do consumidor.
INDEX = re.compile(r'\["(?:[^"\\]|\\.)*"\]')
RESOURCE = re.compile(
    r'^(?P<address>[\w.\[\]?-]+): (?:'
    r'(?:Refreshing state|Reading|Creating|Modifying|Destroying|Importing|Provisioning|'
    r'Still (?:reading|creating|modifying|destroying|importing))\.\.\.|'
    r'(?:Read|Creation|Modifications|Destruction|Import) complete after [0-9hms]+)'
)
SUMMARY = re.compile(r'^(?:Apply|Destroy) complete! Resources: [0-9a-z, .]+$')
ERROR_CODE = re.compile(r'\b(?:[A-Za-z]+(?:Exception|Denied|NotFound)|UnauthorizedOperation|iam:[A-Za-z]+)\b')


def progress(line):
    line = line.rstrip()
    if SUMMARY.fullmatch(line) or line in {"Acquiring state lock. This may take a few moments...", "Releasing state lock. This may take a few moments..."}:
        return line
    match = RESOURCE.match(INDEX.sub("[?]", line))
    if match:
        elapsed = re.search(r'\b([0-9hms]+ elapsed)\]$', line)
        return match.group() + (f" [{elapsed[1]}]" if elapsed else "")
    if "Error acquiring the state lock" in line:
        return "Error acquiring the state lock"
    if line.startswith("Error:"):
        return "Error: consulte o diagnóstico no artifact privado da execução."
    if line.startswith("  with "):
        address = INDEX.sub("[?]", line[7:].rstrip(","))
        if re.fullmatch(r'[\w.\[\]?-]+', address):
            return "  with " + address


if __name__ == "__main__":
    diagnostic = False
    for line in sys.stdin:
        diagnostic |= line.startswith("Error:")
        if message := progress(line):
            print(message, flush=True)
        elif diagnostic and (codes := ERROR_CODE.findall(line)):
            print("  " + ", ".join(codes), flush=True)
