test:
    ruff format --diff
    ruff check
    dmypy run -- .
    pytest

fix:
    ruff format
    ruff check --fix
