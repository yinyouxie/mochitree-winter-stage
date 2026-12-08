import argparse
import base64
import hashlib
from pathlib import Path
import re
import shutil
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile

from prepare_stage import prepare_stage


def build(repo, output, revision):
    if not re.fullmatch(r"[0-9a-f]{40}", revision):
        raise ValueError("Expected a full Git commit SHA for the page update")
    output.mkdir(parents=True, exist_ok=True)
    for name in ("index.html", "app-icon.png", ".nojekyll"):
        shutil.copyfile(repo / name, output / name)
    shutil.copytree(repo / "scenery", output / "scenery", dirs_exist_ok=True)

    update_directory = output / "updates" / "v1"
    update_directory.mkdir(parents=True, exist_ok=True)
    bundle = update_directory / "stage.zip"
    with TemporaryDirectory() as temp:
        stage = Path(temp)
        prepare_stage(repo, stage)
        html = stage / "index.html"
        text = html.read_text(encoding="utf-8").replace(
            "</head>", f'  <meta name="mochi-stage-revision" content="{revision}">\n</head>', 1,
        )
        html.write_text(text, encoding="utf-8", newline="\n")
        with ZipFile(bundle, "w", compression=ZIP_DEFLATED) as archive:
            archive.writestr("revision.txt", revision)
            for asset in sorted(stage.rglob("*")):
                if asset.is_file():
                    path = asset.relative_to(stage).as_posix()
                    if not re.fullmatch(r"index\.html|app-icon\.png|scenery/[a-z0-9-]+\.jpg", path):
                        raise ValueError(f"Unsupported update asset {path}")
                    archive.write(asset, path)
    digest = base64.b64encode(hashlib.sha256(bundle.read_bytes()).digest()).decode("ascii")
    (update_directory / "release.txt").write_text(f"{revision}\n{digest}\n", encoding="ascii", newline="\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    parser.add_argument("revision")
    options = parser.parse_args()
    build(Path(__file__).resolve().parent.parent, options.output, options.revision)
