#!/usr/bin/env python3
"""Compare complete local-dispatch runs in small and large isolated folders."""
import argparse
import json
import os
from pathlib import Path
import shutil
from statistics import median
import subprocess
import sys
import tempfile
from time import perf_counter


def run(script, work, image):
    env = dict(os.environ, TMPDIR=str(work.parent), TMP=str(work.parent), TEMP=str(work.parent))
    start = perf_counter()
    result = subprocess.run(
        [sys.executable, "-B", str(script), "local-dispatch", "--request",
         "顺时针旋转 90 度", "--files", str(image)],
        cwd=work, capture_output=True, encoding="utf-8", check=True, env=env, timeout=120)
    total = perf_counter() - start
    payload = json.loads(result.stdout.rsplit("__FOLDERIS_LOCAL_RESULT__", 1)[1])
    if not payload["success"] or payload["skill"] != "img-rotate" or len(payload["outputs"]) != 1:
        raise RuntimeError("Expected a single local rotation")
    output = Path(payload["outputs"][0])
    if output.parent != work or not output.is_file():
        raise RuntimeError("Unexpected output path")
    from PIL import Image
    with Image.open(image) as src, Image.open(output) as dst:
        if dst.size != src.size[::-1] or dst.format != src.format:
            raise RuntimeError("Wrong dimensions or format")
    return total, payload.get("timing_ms", {})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path, help="JPEG or WebP fixture copy")
    parser.add_argument("--baseline", type=Path)
    parser.add_argument("--runs", type=int, default=5)
    parser.add_argument("--unrelated", type=int, default=10000)
    args = parser.parse_args()
    scripts = {"current": Path(__file__).resolve().parents[1] / "01-finder-sidebar/skills/skills.py"}
    if args.baseline:
        scripts["baseline"] = args.baseline.resolve()
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory).resolve()
        for count in (0, args.unrelated):
            work = root / f"性能 对照 {count}"
            work.mkdir()
            image = work / ("选中" + args.image.suffix)
            shutil.copyfile(args.image, image)
            for i in range(count):
                folder = work / "unrelated" / str(i // 100)
                if i % 100 == 0:
                    folder.mkdir(parents=True)
                (folder / str(i)).touch()
            results = {key: [] for key in scripts}
            for i in range(args.runs + 1):
                for key in list(scripts)[::1 if i % 2 else -1]:
                    row = run(scripts[key], work, image)
                    if i:  # one warm-up per version
                        results[key].append(row)
            if args.image.read_bytes() != image.read_bytes():
                raise RuntimeError("Selected input was modified")
            for key, rows in results.items():
                timing = {k: round(median(r[1][k] for r in rows), 1) for k in rows[0][1]}
                print(json.dumps(dict(unrelated=count, version=key, runs=len(rows),
                                      median_ms=round(1000 * median(r[0] for r in rows), 1),
                                      stages_ms=timing)), flush=True)


if __name__ == "__main__":
    main()
