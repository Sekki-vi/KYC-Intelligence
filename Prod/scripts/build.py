import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / "terraform" / ".build"
TARGETS = {"lambda.zip": ROOT / "backend", "agent.zip": ROOT / "agents"}


def build_python_zip(name: str, source: Path) -> None:
    stage = BUILD / name.removesuffix(".zip")
    shutil.rmtree(stage, ignore_errors=True)
    stage.mkdir(parents=True)
    subprocess.run(
        [sys.executable, "-m", "pip", "install", "--quiet", "--upgrade", "--target", str(stage), "boto3"],
        check=True,
    )
    for file in source.glob("*.py"):
        shutil.copy(file, stage)
    with zipfile.ZipFile(BUILD / name, "w", zipfile.ZIP_DEFLATED) as zf:
        for file in sorted(stage.rglob("*")):
            if file.is_file() and "__pycache__" not in file.parts:
                zf.write(file, file.relative_to(stage))
    shutil.rmtree(stage)


def build_frontend() -> None:
    frontend = ROOT / "frontend"
    standalone = frontend / ".next" / "standalone"
    static_src = frontend / ".next" / "static"
    out_zip = BUILD / "frontend.zip"
    stage = BUILD / "frontend_stage"

    subprocess.run("npm install", cwd=frontend, check=True, shell=True)
    subprocess.run("npm run build", cwd=frontend, check=True, shell=True)

    shutil.rmtree(stage, ignore_errors=True)
    shutil.copytree(standalone, stage)
    static_dst = stage / ".next" / "static"
    if static_src.exists():
        if static_dst.exists():
            shutil.rmtree(static_dst)
        shutil.copytree(static_src, static_dst)
    public_src = frontend / "public"
    if public_src.exists():
        public_dst = stage / "public"
        if public_dst.exists():
            shutil.rmtree(public_dst)
        shutil.copytree(public_src, public_dst)

    if out_zip.exists():
        out_zip.unlink()
    with zipfile.ZipFile(out_zip, "w", zipfile.ZIP_DEFLATED) as zf:
        for file in sorted(stage.rglob("*")):
            if file.is_file():
                zf.write(file, file.relative_to(stage))
    shutil.rmtree(stage)


if __name__ == "__main__":
    BUILD.mkdir(parents=True, exist_ok=True)
    for name, source in TARGETS.items():
        build_python_zip(name, source)
    build_frontend()
