"""Run the shipped Xedats checks in a fresh, isolated Godot project."""

import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile


HERE = Path(__file__).resolve().parent
REPO = HERE.parent
GODOT_ERROR = re.compile(r"^(?:ERROR:|SCRIPT ERROR:)|ObjectDB instances were leaked at exit", re.MULTILINE)
CHECKS = (
    ("Import", "--editor", "--import"),
    ("2D", "res://addons/xedats/Tests_2D/xedats_2d_test.tscn"),
    ("Xebug provider", "res://addons/xedats/Tests_Xebug/xedats_xebug_provider_test.tscn"),
    ("glTF", "res://addons/xedats/Tests_GLTF/GLTF/xedats_gltf_fixture_runner.tscn"),
    ("Overlay doctor", "--script", "res://xedats_ext/doctor.gd"),
)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot", help="Godot executable or path")
    args = parser.parse_args()
    godot = shutil.which(args.godot)
    if godot is None:
        parser.error(f"Godot executable not found: {args.godot}")

    project = Path(tempfile.mkdtemp(prefix="xedats-headless-"))
    print(f"Test project: {project}", flush=True)
    shutil.copyfile(HERE / "project.godot", project / "project.godot")
    shutil.copytree(REPO / "addons", project / "addons")
    shutil.copytree(
        REPO / "packages/XedatsProjectOverlay/xedats_ext", project / "xedats_ext"
    )

    state = project / "test-state"
    state.mkdir()
    (state / ".gdignore").touch()
    env = dict(
        os.environ, XDG_DATA_HOME=str(state), APPDATA=str(state), LOCALAPPDATA=str(state)
    )
    failed = []
    for label, *options in CHECKS:
        print(f"\n=== {label} ===", flush=True)
        command = [godot, "--headless", "--path", str(project), *options]
        try:
            result = subprocess.run(
                command,
                env=env,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                encoding="utf-8",
                errors="replace",
                timeout=180,
            )
        except subprocess.TimeoutExpired as error:
            if error.stdout:
                print(error.stdout.decode("utf-8", errors="replace"), end="", flush=True)
            print(f"{label} timed out after 180 seconds", flush=True)
            failed.append(label)
        else:
            print(result.stdout, end="", flush=True)
            if result.returncode or GODOT_ERROR.search(result.stdout):
                print(f"{label} failed (process exit {result.returncode})", flush=True)
                failed.append(label)
        if failed and label == "Import":
            break

    if failed:
        print(f"Failed: {', '.join(failed)}", flush=True)
        return 1
    print("All Xedats headless checks passed.", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
