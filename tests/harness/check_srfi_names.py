"""Test: design.md D21, "Library names": the SRFI project's name table (src/srfi/scheme/srfi/names.scm)
is docs/srfi.md's survey (every final SRFI, its class and its mnemonic names, a shared name marked ²),
a SRFI that has no (srfi N) library says why, and the project's libraries are named as D21 says: a
file per canonical name, no library for a SRFI that is no library, and no sublibrary named as its
SRFI is, which would make (srfi N name) mean two libraries; and a library renames a SRFI's primitive,
%srfi-<N>-<name>, to <name>, the name its messages give, or to %<name> ("Primitives' names and files")."""

import argparse
import os
import re

from harness import check, log, rlocation

# A row of docs/srfi.md's survey: number, title, class, group, kind, names.
_ROW = re.compile(r'^\| (\d+) \| (.*?) \| (a|b|c|d|a, after threads) \| (\S+|—) \| (\S+|—) \| (.*?) \|')
# An entry of the name table: (N class name ... ["reason"]).
_ENTRY = re.compile(r'^\((\d+) (a|b|c|d|threads)((?: [^\s"()]+)*)(?: "([^"]+)")?\)$')
_CLASSES = {'a, after threads': 'threads'}
# A rename of a SRFI's primitive, %srfi-<N>-<name>: an import's (rename ...) pair, or an export's (rename a b).
_RENAME = re.compile(r'\((?:rename\s+)?(%srfi-\d+-[^\s()]+)\s+([^\s()]+)\s*\)')


def survey(path):
    """docs/srfi.md's survey: {N: (class, [name, ...], [shared?, ...])}."""
    rows = {}
    with open(path, encoding='utf-8') as f:
        for line in f:
            m = _ROW.match(line)
            if m:
                names = [] if m.group(6) == '—' else [n.strip() for n in m.group(6).split(',')]
                rows[int(m.group(1))] = (_CLASSES.get(m.group(3), m.group(3)),
                                         [n.strip('`²').strip('`') for n in names], [n.endswith('²') for n in names])
    return rows


def table(path, problems):
    """The name table: {N: (class, [name, ...], reason or None)}."""
    entries = {}
    with open(path, encoding='utf-8') as f:
        for lineno, line in enumerate(f, 1):
            line = line.strip()
            if not line or line.startswith(';'):
                continue
            m = _ENTRY.match(line)
            if not m:
                problems.append(f'names.scm:{lineno}: not (N class name ... ["reason"]): {line}')
                continue
            n = int(m.group(1))
            if n in entries:
                problems.append(f'names.scm:{lineno}: SRFI {n} again')
            entries[n] = (m.group(2), m.group(3).split(), m.group(4))
    return entries


def srfi_names(o):
    problems = []
    rows = survey(rlocation(o.survey))
    files = [rlocation(p) for p in o.libraries]
    names_scm = [p for p in files if os.path.basename(p) == 'names.scm']
    check(rows and len(names_scm) == 1, f'no survey in {o.survey}, or no names.scm among {o.libraries}')
    entries = table(names_scm[0], problems)

    # The table is the survey.
    for n in sorted(set(rows) | set(entries)):
        if n not in entries:
            problems.append(f'SRFI {n}: in docs/srfi.md\'s survey, not in names.scm')
        elif n not in rows:
            problems.append(f'SRFI {n}: in names.scm, not in docs/srfi.md\'s survey')
        elif rows[n][:2] != entries[n][:2]:
            problems.append(f'SRFI {n}: names.scm says {entries[n][:2]}, docs/srfi.md {rows[n][:2]}')
    owners = {}
    for n, (_, names, _) in entries.items():
        for name in names:
            owners.setdefault(name, []).append(n)
            # (srfi srfi-N), (srfi name-N) and (srfi :N) would read it as another alias.
            if re.search(r'-\d+$', name) or name.startswith(':') or name.startswith('srfi-'):
                problems.append(f'SRFI {n}: its name {name} reads as another alias form')
    for n, (_, names, shared) in rows.items():
        for name, marked in zip(names, shared):
            if marked != (len(owners.get(name, [])) > 1):
                problems.append(f'SRFI {n}: docs/srfi.md\'s ² on {name} (shared: {marked}) is wrong: SRFIs {owners.get(name)} have it')

    # A reason marks a SRFI with no (srfi N) library: every class d one, and R7RS's syntax.
    for n, (cls, _, reason) in entries.items():
        if cls == 'd' and not reason:
            problems.append(f'SRFI {n}: class d, but names.scm gives no reason')
        if reason and cls not in ('b', 'd'):
            problems.append(f'SRFI {n}: class {cls}, but names.scm gives a reason, so it would be no library')

    # The project's libraries.
    count = 0
    for path in files:
        base = os.path.basename(path)
        if not base.endswith('.sld'):
            continue
        count += 1
        parts = base.removesuffix('.sld').split('.')
        if parts[0] != 'srfi' or len(parts) < 2 or not re.fullmatch(r'0|[1-9]\d*', parts[1]):
            problems.append(f'{base}: not srfi.<N>.sld or srfi.<N>.<name>.sld')
            continue
        n = int(parts[1])
        with open(path, encoding='utf-8') as f:
            text = f.read()
        name = '(' + ' '.join(parts) + ')'
        if not re.search(r'\(define-library\s+' + re.escape(name), text):
            problems.append(f'{base}: no (define-library {name} ...)')
        if n not in entries:
            problems.append(f'{base}: SRFI {n} is no final SRFI')
            continue
        cls, names, reason = entries[n]
        if cls == 'd' or (reason and len(parts) == 2):
            problems.append(f'{base}: names.scm says SRFI {n} is no library ({reason})')
        if len(parts) > 2 and parts[2] in names:
            problems.append(f'{base}: a sublibrary named as SRFI {n} is, so (srfi {n} {parts[2]}) would mean two libraries')
        # A SRFI's primitive is renamed to the name its messages give, or to that with a % for the
        # library's own code ("Primitives' names and files").
        for primitive, renamed in _RENAME.findall(re.sub(r';[^\n]*', '', text)):
            own = primitive.split('-', 2)[2]
            if renamed not in (own, '%' + own):
                problems.append(f'{base}: renames {primitive} to {renamed}, but its messages name it {own}: '
                                f'rename it to {own} or %{own}')

    check(not problems, 'The SRFI name table or the SRFI libraries differ from design.md D21 and docs/srfi.md:\n  '
          + '\n  '.join(problems))
    log(f'SRFI names OK: {len(entries)} SRFIs, {sum(len(e[1]) for e in entries.values())} names '
        f'({sum(1 for v in owners.values() if len(v) > 1)} shared), {count} libraries')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--survey', required=True, help='docs/srfi.md')
    parser.add_argument('libraries', nargs='+', help="src/srfi's libraries and names.scm")
    srfi_names(parser.parse_args())
