#!/usr/bin/env python3
"""Step 0 look-dev screenshot & side-by-side comparison tool for Keepwright.

Commands:
  capture <label> [--resolution 1280x720] [--out-root docs/lookdev/shots] [--quality ultra]
      Runs Godot with game/tools/lookdev_capture.gd and saves locked PNG shots + meta.json.

  report --after <dir> [--before <dir>] [--refs docs/lookdev/references] [--out <html_path>]
      Builds a self-contained side-by-side HTML comparison page (Before | After | Reference)
      with FPS / frame-time / draw-call deltas and click-to-zoom lightbox.
"""

from __future__ import annotations

import argparse
import html
import json
import os
import subprocess
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_SHOTS_ROOT = REPO_ROOT / "docs" / "lookdev" / "shots"
DEFAULT_REFS_DIR = REPO_ROOT / "docs" / "lookdev" / "references"
IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".webp"}


def git_head_short() -> str:
    try:
        out = subprocess.check_output(
            ["git", "-C", str(REPO_ROOT), "rev-parse", "--short", "HEAD"],
            text=True,
            stderr=subprocess.DEVNULL,
        ).strip()
        dirty = subprocess.call(
            ["git", "-C", str(REPO_ROOT), "diff", "--quiet"],
            stderr=subprocess.DEVNULL,
        )
        return f"{out}-dirty" if dirty != 0 else out
    except Exception:
        return "unknown"


def cmd_capture(args: argparse.Namespace) -> int:
    out_dir = Path(args.out_root).resolve() / args.label
    out_dir.mkdir(parents=True, exist_ok=True)

    godot_cmd = [
        "godot",
        "--path",
        str(REPO_ROOT / "game"),
        "--resolution",
        args.resolution,
        "--script",
        "res://tools/lookdev_capture.gd",
        "--",
        "--out",
        str(out_dir),
        "--label",
        args.label,
    ]
    if args.gray_clay:
        godot_cmd.append("--gray-clay")
    godot_cmd += ["--quality", args.quality]
    print(f"[lookdev] Running: {' '.join(godot_cmd)}")
    proc = subprocess.run(godot_cmd, cwd=str(REPO_ROOT))
    if proc.returncode != 0:
        print(f"[lookdev] Godot exited with code {proc.returncode}", file=sys.stderr)
        return proc.returncode

    meta_path = out_dir / "meta.json"
    if meta_path.exists():
        meta = json.loads(meta_path.read_text(encoding="utf-8"))
        meta["git_commit"] = git_head_short()
        meta_path.write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")

    print(f"[lookdev] Captured shots in {out_dir}")
    return 0


def load_run(run_dir: Path) -> dict:
    meta_path = run_dir / "meta.json"
    if not meta_path.exists():
        raise FileNotFoundError(f"Missing meta.json in {run_dir}")
    meta = json.loads(meta_path.read_text(encoding="utf-8"))
    meta["_dir"] = run_dir
    return meta


def rel_href(target: Path, html_path: Path) -> str:
    return os.path.relpath(target.resolve(), html_path.resolve().parent).replace(os.sep, "/")


def fmt_stats(shot: dict | None, prev: dict | None = None) -> str:
    if not shot:
        return '<span class="muted">—</span>'
    fps = float(shot.get("fps", 0.0))
    ms = float(shot.get("avg_frame_ms", 0.0))
    tris_m = float(shot.get("primitives", 0)) / 1_000_000.0
    draws = int(shot.get("draw_calls", 0))
    delta_html = ""
    if prev is not None:
        dfps = fps - float(prev.get("fps", 0.0))
        sign = "+" if dfps >= 0 else ""
        cls = "pos" if dfps >= -0.5 else "neg"
        delta_html = f' <span class="delta {cls}">({sign}{dfps:.1f} fps)</span>'
    return f"{fps:.1f} fps · {ms:.1f} ms · {draws} draws · {tris_m:.2f}M tris{delta_html}"


def list_references(refs_dir: Path) -> list[Path]:
    if not refs_dir.exists():
        return []
    return sorted(
        p for p in refs_dir.iterdir()
        if p.is_file() and p.suffix.lower() in IMAGE_EXTS
    )


def cmd_report(args: argparse.Namespace) -> int:
    after_dir = Path(args.after).resolve()
    after = load_run(after_dir)
    before = load_run(Path(args.before).resolve()) if args.before else None
    refs_dir = Path(args.refs).resolve()
    refs = list_references(refs_dir)

    if args.out:
        out_html = Path(args.out).resolve()
    else:
        name = f"compare_{before['label']}_vs_{after['label']}.html" if before else f"report_{after['label']}.html"
        out_html = after_dir.parent / name
    out_html.parent.mkdir(parents=True, exist_ok=True)

    before_by_id = {s["id"]: s for s in before["shots"]} if before else {}

    title = (
        f"Keepwright Look-Dev: {before['label']} vs {after['label']}"
        if before
        else f"Keepwright Look-Dev Baseline: {after['label']}"
    )

    ref_strip_html = ""
    if refs:
        cards = []
        for idx, r in enumerate(refs, start=1):
            href = html.escape(rel_href(r, out_html))
            cards.append(
                f'<figure class="ref-card">'
                f'<img src="{href}" alt="{html.escape(r.name)}" loading="lazy" onclick="openLightbox(this.src, this.alt)">'
                f'<figcaption>Ref #{idx}: {html.escape(r.name)}</figcaption>'
                f"</figure>"
            )
        ref_strip_html = (
            '<section class="refs"><h2>Reference Board</h2>'
            f'<div class="ref-grid">{"".join(cards)}</div></section>'
        )
    else:
        ref_strip_html = (
            '<section class="refs"><h2>Reference Board</h2>'
            '<p class="muted">No reference images yet. Drop 3–5 target images into '
            f'<code>{html.escape(str(refs_dir))}</code> and re-run <code>report</code>.</p></section>'
        )

    refs_by_stem = {r.stem: r for r in refs}

    rows_html = []
    for idx, shot in enumerate(after["shots"]):
        sid = shot["id"]
        prev = before_by_id.get(sid)
        after_img = rel_href(after_dir / shot["file"], out_html)
        ref_path = refs_by_stem.get(sid)
        if ref_path is None and refs and sid.startswith("05_season_"):
            ref_path = refs_by_stem.get("03_overview_summer")

        cols = []
        if before:
            if prev:
                before_img = rel_href(before["_dir"] / prev["file"], out_html)
                cols.append(
                    f'<div class="pane">'
                    f'<div class="pane-head"><span>BEFORE · {html.escape(before["label"])}</span>'
                    f'<span class="stats">{fmt_stats(prev)}</span></div>'
                    f'<img src="{html.escape(before_img)}" alt="Before {html.escape(shot["label"])}" '
                    f'onclick="openLightbox(this.src, this.alt)">'
                    f"</div>"
                )
            else:
                cols.append('<div class="pane empty">No matching before shot</div>')

        cols.append(
            f'<div class="pane">'
            f'<div class="pane-head"><span>{"AFTER" if before else "BASELINE"} · {html.escape(after["label"])}</span>'
            f'<span class="stats">{fmt_stats(shot, prev)}</span></div>'
            f'<img src="{html.escape(after_img)}" alt="After {html.escape(shot["label"])}" '
            f'onclick="openLightbox(this.src, this.alt)">'
            f"</div>"
        )

        if ref_path is not None:
            ref_img = rel_href(ref_path, out_html)
            cols.append(
                f'<div class="pane ref-pane">'
                f'<div class="pane-head"><span>REFERENCE</span>'
                f'<span class="stats">{html.escape(ref_path.name)}</span></div>'
                f'<img src="{html.escape(ref_img)}" alt="Reference {html.escape(ref_path.name)}" '
                f'onclick="openLightbox(this.src, this.alt)">'
                f"</div>"
            )

        col_count = len(cols)
        rows_html.append(
            f'<section class="shot">'
            f'<h3>{html.escape(shot["label"])} <span class="muted">({html.escape(sid)})</span></h3>'
            f'<div class="grid cols-{col_count}">{"".join(cols)}</div>'
            f"</section>"
        )

    gpu = html.escape(str(after.get("gpu", "unknown")))
    res = after.get("resolution", [1280, 720])
    commit_after = html.escape(str(after.get("git_commit", "unknown")))
    commit_before = html.escape(str(before.get("git_commit", "unknown"))) if before else ""
    subtitle = (
        f"Before: {html.escape(before['label'])} ({commit_before}) → "
        f"After: {html.escape(after['label'])} ({commit_after})"
        if before
        else f"Run: {html.escape(after['label'])} ({commit_after})"
    )

    doc = f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>{html.escape(title)}</title>
<style>
  :root {{
    --bg: #111317;
    --panel: #191d24;
    --border: #2a313d;
    --text: #e6ebf2;
    --muted: #8f9aa8;
    --pos: #4ade80;
    --neg: #f87171;
  }}
  * {{ box-sizing: border-box; }}
  body {{
    margin: 0;
    padding: 20px 24px 48px;
    background: var(--bg);
    color: var(--text);
    font: 14px/1.45 system-ui, -apple-system, Segoe UI, sans-serif;
  }}
  header {{
    border-bottom: 1px solid var(--border);
    padding-bottom: 14px;
    margin-bottom: 20px;
  }}
  h1 {{ margin: 0 0 6px; font-size: 20px; }}
  h2 {{ margin: 0 0 10px; font-size: 15px; text-transform: uppercase; letter-spacing: .06em; color: var(--muted); }}
  h3 {{ margin: 0 0 10px; font-size: 15px; }}
  .meta {{ color: var(--muted); font-size: 13px; }}
  .muted {{ color: var(--muted); }}
  .refs {{
    background: var(--panel);
    border: 1px solid var(--border);
    border-radius: 10px;
    padding: 14px 16px;
    margin-bottom: 24px;
  }}
  .ref-grid {{
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(220px, 1fr));
    gap: 12px;
  }}
  .ref-card {{ margin: 0; }}
  .ref-card img {{
    width: 100%;
    height: 150px;
    object-fit: cover;
    border-radius: 6px;
    cursor: zoom-in;
    border: 1px solid var(--border);
  }}
  .ref-card figcaption {{ font-size: 12px; color: var(--muted); margin-top: 4px; }}
  .shot {{ margin-bottom: 26px; }}
  .grid {{ display: grid; gap: 12px; }}
  .cols-1 {{ grid-template-columns: 1fr; }}
  .cols-2 {{ grid-template-columns: repeat(2, minmax(0, 1fr)); }}
  .cols-3 {{ grid-template-columns: repeat(3, minmax(0, 1fr)); }}
  @media (max-width: 1100px) {{ .cols-2, .cols-3 {{ grid-template-columns: 1fr; }} }}
  .pane {{
    background: var(--panel);
    border: 1px solid var(--border);
    border-radius: 10px;
    overflow: hidden;
  }}
  .pane-head {{
    display: flex;
    justify-content: space-between;
    align-items: center;
    gap: 8px;
    padding: 8px 12px;
    font-size: 12px;
    font-weight: 600;
    border-bottom: 1px solid var(--border);
  }}
  .stats {{ font-weight: 400; color: var(--muted); font-variant-numeric: tabular-nums; }}
  .delta.pos {{ color: var(--pos); font-weight: 600; }}
  .delta.neg {{ color: var(--neg); font-weight: 600; }}
  .pane img {{
    display: block;
    width: 100%;
    height: auto;
    cursor: zoom-in;
  }}
  #lightbox {{
    position: fixed;
    inset: 0;
    background: rgba(0, 0, 0, .9);
    display: none;
    align-items: center;
    justify-content: center;
    flex-direction: column;
    padding: 24px;
    z-index: 999;
  }}
  #lightbox.open {{ display: flex; }}
  #lightbox img {{ max-width: 96vw; max-height: 88vh; border-radius: 6px; }}
  #lightbox p {{ color: #d0d7e2; margin-top: 10px; }}
</style>
</head>
<body>
<header>
  <h1>{html.escape(title)}</h1>
  <div class="meta">{subtitle} · {res[0]}×{res[1]} · {gpu}</div>
</header>
{ref_strip_html}
{"".join(rows_html)}
<div id="lightbox" onclick="this.classList.remove('open')">
  <img id="lb-img" src="" alt="">
  <p id="lb-cap"></p>
</div>
<script>
function openLightbox(src, cap) {{
  document.getElementById('lb-img').src = src;
  document.getElementById('lb-cap').textContent = cap;
  document.getElementById('lightbox').classList.add('open');
}}
document.addEventListener('keydown', (e) => {{
  if (e.key === 'Escape') document.getElementById('lightbox').classList.remove('open');
}});
</script>
</body>
</html>
"""
    out_html.write_text(doc, encoding="utf-8")
    print(f"[lookdev] Wrote comparison page: {out_html}")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Keepwright Step 0 look-dev capture & comparison tool")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_cap = sub.add_parser("capture", help="Capture locked camera shots from Bohus Fortress")
    p_cap.add_argument("label", help="Run label, e.g. 00_baseline or 01_gray_clay")
    p_cap.add_argument("--resolution", default="1280x720", help="Viewport resolution WxH (default 1280x720)")
    p_cap.add_argument("--out-root", default=str(DEFAULT_SHOTS_ROOT), help="Root directory for shot runs")
    p_cap.add_argument("--gray-clay", action="store_true", help="Override all solid materials with plain gray clay and hide foliage cards")
    p_cap.add_argument("--quality", default="ultra", choices=["low", "medium", "high", "ultra"], help="Graphics quality preset to capture with (default: ultra, the look-dev reference)")
    p_cap.set_defaults(func=cmd_capture)

    p_rep = sub.add_parser("report", help="Generate side-by-side HTML comparison page")
    p_rep.add_argument("--after", required=True, help="Path to the after (or single) shot run directory")
    p_rep.add_argument("--before", default=None, help="Optional path to the before shot run directory")
    p_rep.add_argument("--refs", default=str(DEFAULT_REFS_DIR), help="Directory of reference board images")
    p_rep.add_argument("--out", default=None, help="Output HTML file path")
    p_rep.set_defaults(func=cmd_report)

    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
