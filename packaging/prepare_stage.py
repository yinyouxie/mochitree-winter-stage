import argparse
from pathlib import Path
import shutil


def replace_once(text, old, new):
    if text.count(old) != 1:
        raise ValueError(f"Expected one occurrence of {old!r} in index.html")
    return text.replace(old, new)


def prepare_stage(repo, destination):
    destination.mkdir(parents=True, exist_ok=True)
    html = (repo / "index.html").read_text(encoding="utf-8")
    html = replace_once(html, "</head>", '  <script src="./native.js"></script>\n</head>')
    hands_cdn = "https://cdn.jsdelivr.net/npm/@mediapipe/hands@0.4.1675469240/"
    if html.count(hands_cdn) != 2:
        raise ValueError("The bundled MediaPipe version must match index.html")
    html = html.replace(hands_cdn, "./hands/")
    html = replace_once(
        html, "window.location.href.split('#')[0]",
        "'https://yinyouxie.github.io/mochitree-winter-stage/'",
    )
    html = replace_once(
        html, "        if (!latestPosterDataUrl) return;",
        "        if (!latestPosterDataUrl) return;\n"
        "        if (window.saveMochiPostcard?.(latestPosterDataUrl)) return;",
    )
    (destination / "index.html").write_text(html, encoding="utf-8", newline="\n")
    shutil.copyfile(repo / "app-icon.png", destination / "app-icon.png")
    shutil.copytree(repo / "scenery", destination / "scenery", dirs_exist_ok=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    prepare_stage(Path(__file__).resolve().parent.parent, parser.parse_args().output)
