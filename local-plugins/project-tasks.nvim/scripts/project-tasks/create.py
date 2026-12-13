"""Run the pinned template's creation wizard with a language filter."""

import sys
from importlib import import_module
from pathlib import Path


def main():
    directory, language = sys.argv[1:]
    sys.path.insert(0, str(Path(directory) / "template" / "tools"))
    cli = import_module("gramgen.cli")
    if language != "mixed":
        # Limit the wizard's choices while the generated project gets the full toolset.
        cli.TYPES = {key: kind for key, kind in cli.TYPES.items() if kind.language == language}
        if not cli.TYPES:
            raise SystemExit(f"No project types for language {language!r} in the CMake template")
    return cli.main(["create"])


if __name__ == "__main__":
    raise SystemExit(main())
