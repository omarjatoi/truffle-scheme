# Fixtures: the Exceptions table

The SRFI runner's own tests (tests/srfi-ours/README.md) read this table, in tests/srfi/README.md's
form.

## Exceptions

| SRFI | Test | Upstream's result | The SRFI |
|---|---|---|---|
| 9001 | `listed failure` | 1 | A listed test that fails: the SRFI passes. |
| 9003 | `listed but passing` | 1 | A listed test that passes: the SRFI fails. |
