#!/usr/bin/env python3
"""Choose which apps a build workflow should build.

Both build matrices used to be all-or-nothing: 25 jobs or none. That is why
proving the Linux build had to happen on a laptop rather than in CI, and it is
why a dispatch made by mistake cost a month's Windows minutes rather than a
few. `apps` narrows it -- `pharma_pos` is one job.

Reads `.github/apps.json`, writes `matrix` and `count` to $GITHUB_OUTPUT.

An unknown name is a hard error, deliberately. The alternative is an empty
matrix, which GitHub reports as a green run that built nothing -- exactly the
kind of silent success this repository has been bitten by twice: a publish
step that skipped because a secret was empty, and a scaffold step that skipped
because a directory existed but held no project.
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
CATALOGUE = os.path.join(HERE, os.pardir, "apps.json")


def pick(requested: str, apps: list) -> list:
    """Filter `apps` by a comma-separated list of names. Blank means all."""
    wanted = [w.strip() for w in requested.split(",") if w.strip()]
    if not wanted:
        return apps

    known = {a["name"]: a for a in apps}
    unknown = [w for w in wanted if w not in known]
    if unknown:
        raise SystemExit(
            f"unknown app name(s): {', '.join(unknown)}\n"
            f"known names are:\n  " + "\n  ".join(sorted(known)) + "\n"
            "Nothing was built. Fix the spelling and dispatch again."
        )

    # Keep the catalogue's order rather than the order they were typed, so two
    # dispatches asking for the same set produce the same job list.
    return [a for a in apps if a["name"] in set(wanted)]


def main() -> None:
    with open(CATALOGUE) as f:
        apps = json.load(f)["apps"]

    chosen = pick(os.environ.get("APPS", ""), apps)

    # Cannot happen -- a blank request returns everything and a named one is
    # validated above -- but an empty matrix is the failure this script exists
    # to prevent, so it is checked rather than reasoned about.
    if not chosen:
        raise SystemExit("refusing to build an empty matrix")

    for a in chosen:
        print(f"  {a['name']:28} {a['path']:34} -> {a['exe']}", file=sys.stderr)
    print(f"building {len(chosen)} of {len(apps)}", file=sys.stderr)

    out = os.environ.get("GITHUB_OUTPUT")
    if out:
        with open(out, "a") as f:
            f.write(f"matrix={json.dumps(chosen)}\n")
            f.write(f"count={len(chosen)}\n")
    else:
        print(json.dumps(chosen))


if __name__ == "__main__":
    main()
