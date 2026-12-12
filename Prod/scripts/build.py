import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / "terraform" / ".build"
TARGETS = {"lambda.zip": ROOT / "backend", "agent.zip": ROOT / "agents"}

def build(name, source):
    stage = BUILD / name.removesuffix(".zip")
    shutil.rmtree(stage, ignore_errors=True)
    stage.mkdir(parents=True)
    subprocess.run(
        [sys.executable, "-m", "pip", "install", "--quiet", "--upgrade", "--target", str(stage), "boto3"],
        check=True,
    )
    for file in source.glob("*.py"):
        shutil.copy(file, stage)
    with zipfile.Zipfile(BUILD / name, "w", zipfile.ZIP_DEFLATED) as zf:
        for file in sorted(stage.rglob("*")):
            if file.is_file() and "__pycache__" not in file.parts:
                zf.write(file, file.relative_to(stage))
    shutil.rmtree(stage)

if __name__ == "__main__":
    BUILD.mkdir(parents=True, exist_ok=True)
    for name, source in TARGETS.items():
        build(name, source)
