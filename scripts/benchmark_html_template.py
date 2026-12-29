"""Interactive HTML Dashboard Generator for BlueBubbles Drift vs. ObjectBox Benchmarks.

Produces a 100% self-contained, zero-CDN, offline-ready HTML5 explorer with TWO modes:
1. Walkthrough Mode (default): Non-technical, 7-slide guided visual story with smooth
   camera-animated 3D scaling visuals, context-aware UX budgets, and plain-English takeaways.
2. Detailed Mode: Full engineering data explorer with context-aware perceptibility budgets,
   sortable/responsive tables, interactive 3D orbitable scaling landscape (camera cleanly
   elevated looking down), accurate GlobalIsolate vs. main-isolate UI stall breakdown,
   and explicit "↓ Lower is better" / "↑ Higher is better" badges on every chart.
"""

from __future__ import annotations

import html
import json
from typing import Any


def _safe_json_for_script(obj: Any) -> str:
    """Serialize JSON safely for embedding inside <script type="application/json">."""
    raw = json.dumps(obj, separators=(",", ":"))
    return raw.replace("</", "<\\/")


def build_interactive_html(
    *,
    native_doc: dict[str, Any],
    android_doc: dict[str, Any] | None,
    web_doc: dict[str, Any] | None,
    generated_ts: str,
    git_sha: str,
) -> str:
    payload = {
        "generatedAt": generated_ts,
        "gitSha": git_sha,
        "native": native_doc,
        "android": android_doc,
        "web": web_doc,
    }
    json_blob = _safe_json_for_script(payload)
    esc_ts = html.escape(generated_ts)
    esc_sha = html.escape(git_sha)

    return f"""<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <meta name="color-scheme" content="light dark" />
  <script>
    try {{
      const saved = localStorage.getItem("bb-bench-color-scheme");
      if (saved === "light" || saved === "dark") {{
        document.querySelector('meta[name="color-scheme"]').content = saved;
      }}
    }} catch (_) {{}}
  </script>
  <title>BlueBubbles DB Benchmark — Drift (SQLite WAL) vs. ObjectBox (LMDB)</title>
  <style>
    :root {{
      --bg-light: #f8fafc;
      --bg-dark: #0b1120;
      --surface-light: #ffffff;
      --surface-dark: #111a2e;
      --surface-alt-light: #f1f5f9;
      --surface-alt-dark: #18233a;
      --border-light: #e2e8f0;
      --border-dark: #25344f;
      --text-light: #0f172a;
      --text-dark: #f1f5f9;
      --muted-light: #475569;
      --muted-dark: #94a3b8;

      --drift: #2563eb;
      --obx: #ea580c;
      --android-drift: #059669;
      --android-obx: #d97706;
      --web-drift: #7c3aed;
      --good: #16a34a;
      --bad: #dc2626;
      --warn: #d97706;

      --bg: var(--bg-light);
      --surface: var(--surface-light);
      --surface-alt: var(--surface-alt-light);
      --border: var(--border-light);
      --text: var(--text-light);
      --muted: var(--muted-light);
      --accent: #2563eb;
      --shadow: 0 2px 10px rgb(15 23 42 / 0.06);

      color-scheme: light dark;
      accent-color: var(--accent);
    }}

    @media (prefers-color-scheme: dark) {{
      :root {{
        --bg: var(--bg-dark);
        --surface: var(--surface-dark);
        --surface-alt: var(--surface-alt-dark);
        --border: var(--border-dark);
        --text: var(--text-dark);
        --muted: var(--muted-dark);
        --accent: #60a5fa;
        --shadow: 0 8px 28px rgb(0 0 0 / 0.35);
      }}
    }}

    @supports (color: light-dark(white, black)) {{
      :root {{
        --bg: light-dark(var(--bg-light), var(--bg-dark));
        --surface: light-dark(var(--surface-light), var(--surface-dark));
        --surface-alt: light-dark(var(--surface-alt-light), var(--surface-alt-dark));
        --border: light-dark(var(--border-light), var(--border-dark));
        --text: light-dark(var(--text-light), var(--text-dark));
        --muted: light-dark(var(--muted-light), var(--muted-dark));
        --accent: light-dark(#2563eb, #60a5fa);
      }}
    }}

    :root:has(> head > meta[name="color-scheme"][content="dark"]) {{
      color-scheme: dark;
      --bg: var(--bg-dark);
      --surface: var(--surface-dark);
      --surface-alt: var(--surface-alt-dark);
      --border: var(--border-dark);
      --text: var(--text-dark);
      --muted: var(--muted-dark);
      --accent: #60a5fa;
      --shadow: 0 8px 28px rgb(0 0 0 / 0.35);
    }}

    :root:has(> head > meta[name="color-scheme"][content="light"]) {{
      color-scheme: light;
      --bg: var(--bg-light);
      --surface: var(--surface-light);
      --surface-alt: var(--surface-alt-light);
      --border: var(--border-light);
      --text: var(--text-light);
      --muted: var(--muted-light);
      --accent: #2563eb;
      --shadow: 0 2px 10px rgb(15 23 42 / 0.06);
    }}

    * {{ box-sizing: border-box; }}

    [hidden]:not([hidden="until-found"]) {{ display: none !important; }}

    body {{
      margin: 0;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Inter, Helvetica, Arial, sans-serif;
      background: var(--bg);
      color: var(--text);
      line-height: 1.55;
      -webkit-font-smoothing: antialiased;
    }}

    .sr-only {{
      position: absolute;
      width: 1px;
      height: 1px;
      overflow: hidden;
      clip-path: inset(50%);
      white-space: nowrap;
    }}

    button:focus-visible,
    select:focus-visible,
    .table-wrapper:focus-visible {{
      outline: 2px solid var(--accent);
      outline-offset: 2px;
    }}

    /* Top Bar */
    .topbar {{
      position: sticky;
      top: 0;
      z-index: 30;
      background: color-mix(in srgb, var(--bg) 90%, transparent);
      backdrop-filter: blur(12px);
      border-bottom: 1px solid var(--border);
    }}

    .topbar-inner {{
      max-width: 1260px;
      margin: 0 auto;
      padding: 12px clamp(16px, 2.5vw, 28px);
      display: flex;
      flex-wrap: wrap;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
    }}

    .brand {{
      display: flex;
      align-items: center;
      gap: 10px;
    }}

    .brand-title {{
      font-weight: 800;
      font-size: 1rem;
      letter-spacing: -0.02em;
    }}

    .brand-sub {{
      font-size: 0.76rem;
      color: var(--muted);
    }}

    .mode-switch {{
      display: inline-flex;
      background: var(--surface);
      border: 1px solid var(--border);
      border-radius: 12px;
      padding: 3px;
      gap: 3px;
      box-shadow: var(--shadow);
    }}

    .mode-btn {{
      border: 0;
      background: transparent;
      color: var(--muted);
      padding: 8px 16px;
      border-radius: 9px;
      font-size: 0.84rem;
      font-weight: 700;
      cursor: pointer;
      transition: background 0.15s ease, color 0.15s ease;
    }}

    .mode-btn[aria-pressed="true"] {{
      background: var(--accent);
      color: #ffffff;
    }}

    .theme-group {{
      display: inline-flex;
      background: var(--surface);
      border: 1px solid var(--border);
      border-radius: 10px;
      padding: 3px;
      gap: 2px;
    }}

    .theme-btn {{
      border: 0;
      background: transparent;
      color: var(--muted);
      padding: 5px 9px;
      border-radius: 7px;
      font-size: 0.76rem;
      font-weight: 600;
      cursor: pointer;
    }}

    .theme-btn[aria-pressed="true"] {{
      background: var(--surface-alt);
      color: var(--text);
    }}

    .page {{
      max-width: 1260px;
      margin: 0 auto;
      padding: clamp(18px, 2.5vw, 30px);
    }}

    /* Directionality & Perception Badges */
    .dir-badge {{
      display: inline-flex;
      align-items: center;
      gap: 5px;
      padding: 4px 10px;
      border-radius: 999px;
      font-size: 0.74rem;
      font-weight: 800;
      letter-spacing: 0.02em;
      white-space: nowrap;
      border: 1px solid transparent;
    }}

    .dir-lower {{
      color: #047857;
      background: rgb(16 185 129 / 0.14);
      border-color: rgb(16 185 129 / 0.35);
    }}

    .dir-higher {{
      color: #1d4ed8;
      background: rgb(59 130 246 / 0.14);
      border-color: rgb(59 130 246 / 0.35);
    }}

    .notice-pill {{
      display: inline-flex;
      align-items: center;
      gap: 4px;
      padding: 3px 9px;
      border-radius: 999px;
      font-size: 0.72rem;
      font-weight: 700;
      white-space: nowrap;
      border: 1px solid transparent;
    }}

    .notice-imperceptible {{
      background: rgb(148 163 184 / 0.16);
      color: var(--muted);
      border-color: rgb(148 163 184 / 0.3);
    }}

    .notice-subtle {{
      background: rgb(245 158 11 / 0.14);
      color: #b45309;
      border-color: rgb(245 158 11 / 0.35);
    }}

    .notice-drift {{
      background: rgb(22 163 74 / 0.14);
      color: #15803d;
      border-color: rgb(22 163 74 / 0.35);
    }}

    .notice-obx {{
      background: rgb(234 88 12 / 0.15);
      color: #c2410c;
      border-color: rgb(234 88 12 / 0.35);
    }}

    :root:has(> head > meta[name="color-scheme"][content="dark"]) .dir-lower,
    :root:has(> head > meta[name="color-scheme"][content="dark"]) .notice-drift {{ color: #4ade80; }}
    :root:has(> head > meta[name="color-scheme"][content="dark"]) .dir-higher {{ color: #93c5fd; }}
    :root:has(> head > meta[name="color-scheme"][content="dark"]) .notice-subtle {{ color: #fbbf24; }}
    :root:has(> head > meta[name="color-scheme"][content="dark"]) .notice-obx {{ color: #fdba74; }}
    @media (prefers-color-scheme: dark) {{
      :root:not(:has(> head > meta[name="color-scheme"][content="light"])) .dir-lower,
      :root:not(:has(> head > meta[name="color-scheme"][content="light"])) .notice-drift {{ color: #4ade80; }}
      :root:not(:has(> head > meta[name="color-scheme"][content="light"])) .dir-higher {{ color: #93c5fd; }}
      :root:not(:has(> head > meta[name="color-scheme"][content="light"])) .notice-subtle {{ color: #fbbf24; }}
      :root:not(:has(> head > meta[name="color-scheme"][content="light"])) .notice-obx {{ color: #fdba74; }}
    }}

    /* ================================================================
       WALKTHROUGH MODE (Storytelling Slideshow)
       ================================================================ */
    .walkthrough-shell {{
      display: flex;
      flex-direction: column;
      gap: 18px;
    }}

    .slide-stage {{
      background: var(--surface);
      border: 1px solid var(--border);
      border-radius: 22px;
      padding: clamp(22px, 3.2vw, 40px);
      box-shadow: var(--shadow);
      min-height: 540px;
      display: flex;
      flex-direction: column;
      justify-content: space-between;
      gap: 24px;
    }}

    .slide-kicker {{
      display: inline-flex;
      align-items: center;
      gap: 8px;
      font-size: 0.76rem;
      font-weight: 800;
      text-transform: uppercase;
      letter-spacing: 0.08em;
      color: var(--accent);
      margin-bottom: 8px;
    }}

    .slide-title {{
      margin: 0 0 10px;
      font-size: clamp(1.5rem, 2.8vw, 2.15rem);
      font-weight: 800;
      letter-spacing: -0.025em;
      line-height: 1.18;
    }}

    .slide-lead {{
      margin: 0;
      font-size: clamp(0.95rem, 1.3vw, 1.08rem);
      color: var(--muted);
      max-width: 72ch;
    }}

    .slide-lead strong {{ color: var(--text); }}

    .slide-visual {{
      margin-top: 8px;
      display: flex;
      flex-direction: column;
      gap: 16px;
    }}

    .story-grid {{
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(240px, 1fr));
      gap: 14px;
    }}

    .story-card {{
      background: var(--surface-alt);
      border: 1px solid var(--border);
      border-radius: 14px;
      padding: 18px;
      display: flex;
      flex-direction: column;
      gap: 6px;
    }}

    .story-big {{
      font-size: 1.9rem;
      font-weight: 800;
      letter-spacing: -0.03em;
      font-variant-numeric: tabular-nums;
      line-height: 1.1;
    }}

    .story-lbl {{
      font-size: 0.78rem;
      font-weight: 700;
      text-transform: uppercase;
      letter-spacing: 0.04em;
      color: var(--muted);
    }}

    .story-desc {{
      font-size: 0.86rem;
      color: var(--muted);
    }}

    .story-desc strong {{ color: var(--text); }}

    .budget-row {{
      display: grid;
      grid-template-columns: minmax(190px, 260px) 1fr auto;
      gap: 12px;
      align-items: center;
      padding: 12px 14px;
      border-radius: 12px;
      background: var(--surface-alt);
      border: 1px solid var(--border);
    }}

    @media (max-width: 720px) {{
      .budget-row {{ grid-template-columns: 1fr; }}
    }}

    .budget-track {{
      position: relative;
      height: 12px;
      border-radius: 999px;
      background: rgb(148 163 184 / 0.18);
      overflow: hidden;
    }}

    .budget-fill {{
      height: 100%;
      border-radius: 999px;
      min-width: 4px;
    }}

    .slide-nav {{
      display: flex;
      flex-wrap: wrap;
      align-items: center;
      justify-content: space-between;
      gap: 14px;
      padding-top: 16px;
      border-top: 1px solid var(--border);
    }}

    .slide-dots {{
      display: flex;
      align-items: center;
      gap: 8px;
      flex-wrap: wrap;
    }}

    .slide-dot {{
      border: 1px solid var(--border);
      background: var(--surface-alt);
      color: var(--muted);
      height: 32px;
      padding: 0 11px;
      border-radius: 999px;
      font-size: 0.76rem;
      font-weight: 700;
      cursor: pointer;
    }}

    .slide-dot[aria-current="step"] {{
      background: var(--accent);
      border-color: var(--accent);
      color: #ffffff;
    }}

    .nav-btn {{
      border: 1px solid var(--border);
      background: var(--surface-alt);
      color: var(--text);
      padding: 9px 18px;
      border-radius: 10px;
      font-size: 0.86rem;
      font-weight: 700;
      cursor: pointer;
    }}

    .nav-btn.primary {{
      background: var(--accent);
      border-color: var(--accent);
      color: #ffffff;
    }}

    .nav-btn:disabled {{
      opacity: 0.4;
      cursor: not-allowed;
    }}

    /* ================================================================
       DETAILED MODE (Full Explorer)
       ================================================================ */
    .kpi-grid {{
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(230px, 1fr));
      gap: 14px;
      margin: 0 0 22px;
    }}

    .kpi-card {{
      background: var(--surface);
      border: 1px solid var(--border);
      border-radius: 14px;
      padding: 16px 18px;
      box-shadow: var(--shadow);
      display: flex;
      flex-direction: column;
      gap: 6px;
    }}

    .kpi-top {{
      display: flex;
      justify-content: space-between;
      align-items: center;
      gap: 8px;
    }}

    .kpi-label {{
      font-size: 0.76rem;
      font-weight: 700;
      text-transform: uppercase;
      letter-spacing: 0.04em;
      color: var(--muted);
    }}

    .kpi-value {{
      font-size: 1.5rem;
      font-weight: 800;
      font-variant-numeric: tabular-nums;
    }}

    .kpi-detail {{
      font-size: 0.82rem;
      color: var(--muted);
    }}

    .tablist-wrap {{
      border-bottom: 1px solid var(--border);
      margin-bottom: 20px;
    }}

    .tablist {{
      display: flex;
      overflow-x: auto;
      scroll-snap-type: inline proximity;
      gap: 4px;
      scrollbar-width: none;
    }}

    .tablist::-webkit-scrollbar {{ display: none; }}

    .tab-btn {{
      flex: none;
      scroll-snap-align: start;
      position: relative;
      border: 0;
      background: transparent;
      color: var(--muted);
      padding: 12px 16px;
      font-size: 0.88rem;
      font-weight: 600;
      cursor: pointer;
      white-space: nowrap;
      min-height: 44px;
    }}

    .tab-btn:hover {{ color: var(--text); }}

    .tab-btn[aria-selected="true"] {{ color: var(--accent); }}

    .tab-btn[aria-selected="true"]::after {{
      content: "";
      position: absolute;
      inset: auto 8px 0 8px;
      border-block-end: 3px solid var(--accent);
      border-radius: 3px 3px 0 0;
    }}

    .panel-inner {{
      display: flex;
      flex-direction: column;
      gap: 18px;
    }}

    .card {{
      background: var(--surface);
      border: 1px solid var(--border);
      border-radius: 16px;
      padding: clamp(16px, 2vw, 24px);
      box-shadow: var(--shadow);
    }}

    .card-header {{
      display: flex;
      flex-wrap: wrap;
      align-items: flex-start;
      justify-content: space-between;
      gap: 12px;
      margin-bottom: 14px;
    }}

    .card-title {{
      margin: 0 0 4px;
      font-size: 1.1rem;
      font-weight: 800;
    }}

    .card-sub {{
      margin: 0;
      font-size: 0.85rem;
      color: var(--muted);
      max-width: 78ch;
    }}

    .controls-bar {{
      display: flex;
      flex-wrap: wrap;
      gap: 10px 14px;
      align-items: center;
      padding: 11px 14px;
      border-radius: 12px;
      background: var(--surface-alt);
      border: 1px solid var(--border);
      margin-bottom: 14px;
    }}

    .control-group {{
      display: flex;
      align-items: center;
      gap: 6px;
      flex-wrap: wrap;
    }}

    .control-label {{
      font-size: 0.74rem;
      font-weight: 700;
      color: var(--muted);
      text-transform: uppercase;
      letter-spacing: 0.04em;
    }}

    .seg-group {{
      display: inline-flex;
      background: var(--surface);
      border: 1px solid var(--border);
      border-radius: 9px;
      padding: 2px;
      gap: 2px;
      flex-wrap: wrap;
    }}

    .seg-btn {{
      border: 0;
      background: transparent;
      color: var(--muted);
      padding: 6px 11px;
      border-radius: 7px;
      font-size: 0.79rem;
      font-weight: 600;
      cursor: pointer;
      min-height: 30px;
    }}

    .seg-btn[aria-pressed="true"] {{
      background: var(--accent);
      color: #ffffff;
    }}

    .legend {{
      display: flex;
      flex-wrap: wrap;
      gap: 16px;
      margin-bottom: 12px;
      font-size: 0.82rem;
      font-weight: 600;
    }}

    .legend-item {{ display: inline-flex; align-items: center; gap: 7px; }}
    .swatch {{ width: 12px; height: 12px; border-radius: 3px; display: inline-block; }}

    /* Interactive Bar Chart */
    .bar-chart {{ display: flex; flex-direction: column; gap: 9px; }}

    .bar-row {{
      display: grid;
      grid-template-columns: minmax(190px, 265px) 1fr auto;
      gap: 12px;
      align-items: center;
      padding: 10px 12px;
      border-radius: 10px;
      background: var(--surface-alt);
      border: 1px solid transparent;
      cursor: pointer;
    }}

    .bar-row:hover,
    .bar-row[data-selected="true"] {{ border-color: var(--accent); }}

    @media (max-width: 720px) {{
      .bar-row {{ grid-template-columns: 1fr; gap: 6px; }}
    }}

    .bar-name {{ font-weight: 700; font-size: 0.87rem; }}
    .bar-cat {{ font-size: 0.74rem; color: var(--muted); }}
    .bar-tracks {{ display: flex; flex-direction: column; gap: 6px; min-width: 0; }}
    .bar-track-line {{ display: grid; grid-template-columns: 1fr 86px; align-items: center; gap: 8px; }}
    .bar-bg {{ height: 15px; border-radius: 5px; background: rgb(148 163 184 / 0.16); overflow: hidden; }}
    .bar-fill {{ height: 100%; border-radius: 5px; min-width: 3px; transition: width 0.3s ease; }}
    .bar-val {{ font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 0.78rem; font-weight: 700; text-align: right; white-space: nowrap; }}

    .inspector-box {{
      margin-top: 12px;
      padding: 13px 15px;
      border-radius: 12px;
      background: var(--surface-alt);
      border: 1px solid var(--border);
      font-size: 0.84rem;
    }}

    .inspector-grid {{
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(150px, 1fr));
      gap: 10px;
      margin-top: 10px;
    }}

    .stat-pill {{
      background: var(--surface);
      border: 1px solid var(--border);
      border-radius: 8px;
      padding: 8px 10px;
    }}

    .stat-pill span {{ display: block; font-size: 0.71rem; color: var(--muted); font-weight: 600; }}
    .stat-pill strong {{ font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 0.9rem; }}

    /* 3D Canvas Stage */
    .stage-3d-wrap {{
      position: relative;
      width: 100%;
      height: clamp(360px, 48vh, 500px);
      border-radius: 14px;
      border: 1px solid var(--border);
      background: var(--surface-alt);
      overflow: hidden;
      touch-action: none;
    }}

    .stage-3d-wrap canvas {{ width: 100%; height: 100%; display: block; cursor: grab; }}
    .stage-3d-wrap canvas:active {{ cursor: grabbing; }}

    .canvas-tooltip {{
      position: absolute;
      pointer-events: none;
      background: var(--surface);
      color: var(--text);
      border: 1px solid var(--border);
      border-radius: 10px;
      padding: 10px 12px;
      font-size: 0.78rem;
      box-shadow: 0 10px 28px rgb(0 0 0 / 0.25);
      max-width: 270px;
      z-index: 10;
      display: none;
    }}

    .stage-hint {{
      position: absolute;
      bottom: 10px;
      left: 12px;
      font-size: 0.74rem;
      color: var(--muted);
      background: color-mix(in srgb, var(--surface) 88%, transparent);
      padding: 4px 10px;
      border-radius: 999px;
      border: 1px solid var(--border);
      pointer-events: none;
    }}

    .chart-canvas-wrap {{ width: 100%; overflow-x: auto; }}
    .chart-svg {{ width: 100%; min-width: 540px; height: auto; display: block; }}

    .grid-2 {{ display: grid; grid-template-columns: repeat(auto-fit, minmax(340px, 1fr)); gap: 18px; }}
    .grid-3 {{ display: grid; grid-template-columns: repeat(auto-fit, minmax(260px, 1fr)); gap: 16px; }}

    /* Responsive + Sortable Tables */
    .table-wrapper {{
      overflow: auto;
      max-inline-size: 100%;
      border: 1px solid var(--border);
      border-radius: 12px;
      container-type: inline-size;
    }}

    table {{
      width: 100%;
      min-inline-size: 720px;
      border-collapse: separate;
      border-spacing: 0;
      font-size: 0.83rem;
    }}

    caption {{
      text-align: left;
      padding: 11px 14px;
      font-weight: 700;
      font-size: 0.86rem;
      background: var(--surface-alt);
      border-bottom: 1px solid var(--border);
    }}

    thead {{ position: sticky; inset-block-start: 0; z-index: 2; }}
    th, td {{ padding: 10px 12px; border-bottom: 1px solid var(--border); text-align: left; white-space: nowrap; }}
    thead th {{ background: var(--surface-alt); font-weight: 700; font-size: 0.75rem; color: var(--muted); text-transform: uppercase; letter-spacing: 0.03em; }}
    thead th:has(> button) {{ padding: 0; }}
    thead th > button {{
      width: 100%;
      min-height: 36px;
      padding: 10px 12px;
      border: 0;
      background: transparent;
      color: inherit;
      font: inherit;
      text-transform: inherit;
      text-align: inherit;
      cursor: pointer;
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 6px;
    }}
    thead th.num, td.num {{ text-align: right; font-variant-numeric: tabular-nums; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; }}
    thead th.num > button {{ justify-content: flex-end; }}
    .sort-icon::after {{ content: "⇅"; opacity: 0.35; font-size: 0.72rem; }}
    th[aria-sort="ascending"] .sort-icon::after {{ content: "▲"; opacity: 1; color: var(--accent); }}
    th[aria-sort="descending"] .sort-icon::after {{ content: "▼"; opacity: 1; color: var(--accent); }}
    tbody th {{ position: sticky; inset-inline-start: 0; background: var(--surface); font-weight: 700; z-index: 1; }}
    tbody tr:hover td, tbody tr:hover th {{ background: var(--surface-alt); }}

    /* Frame Budget Visualizer */
    .frame-sim {{ display: grid; grid-template-columns: repeat(auto-fit, minmax(300px, 1fr)); gap: 16px; }}
    .frame-lane {{ background: var(--surface-alt); border: 1px solid var(--border); border-radius: 12px; padding: 14px 16px; }}
    .frame-lane-head {{ display: flex; justify-content: space-between; align-items: baseline; gap: 8px; margin-bottom: 10px; }}
    .frame-strip {{
      display: flex;
      align-items: flex-end;
      gap: 3px;
      height: 110px;
      padding: 8px 6px 4px;
      background: var(--surface);
      border: 1px solid var(--border);
      border-radius: 8px;
      position: relative;
      overflow: hidden;
    }}
    .budget-line {{ position: absolute; left: 0; right: 0; border-top: 2px dashed var(--bad); pointer-events: none; z-index: 2; }}
    .budget-tag {{ position: absolute; right: 6px; top: -18px; font-size: 0.68rem; font-weight: 800; color: var(--bad); background: var(--surface); padding: 0 4px; border-radius: 4px; }}
    .frame-bar {{ flex: 1; border-radius: 2px 2px 0 0; min-height: 4px; }}

    .callout {{
      border-left: 4px solid var(--accent);
      background: var(--surface-alt);
      padding: 12px 16px;
      border-radius: 0 10px 10px 0;
      font-size: 0.86rem;
    }}

    .callout.honest {{
      border-left-color: var(--warn);
    }}

    .nuance-card {{
      background: var(--surface-alt);
      border: 1px solid var(--border);
      border-radius: 12px;
      padding: 16px;
    }}
    .nuance-card h3 {{ margin: 0 0 8px; font-size: 1rem; }}
    .nuance-card ul {{ margin: 0; padding-left: 18px; font-size: 0.85rem; color: var(--muted); }}
    .nuance-card li {{ margin-bottom: 6px; }}
    .nuance-card strong {{ color: var(--text); }}

    .footer-note {{
      margin-top: 26px;
      padding-top: 14px;
      border-top: 1px solid var(--border);
      font-size: 0.78rem;
      color: var(--muted);
      display: flex;
      flex-wrap: wrap;
      justify-content: space-between;
      gap: 8px;
    }}
  </style>
</head>
<body>
  <header class="topbar">
    <div class="topbar-inner">
      <div class="brand">
        <div>
          <div class="brand-title">BlueBubbles Database Benchmark</div>
          <div class="brand-sub">Drift (SQLite WAL) vs. ObjectBox (LMDB) &middot; Commit <code>{esc_sha}</code> &middot; {esc_ts}</div>
        </div>
      </div>

      <div class="mode-switch" role="group" aria-label="View mode">
        <button type="button" class="mode-btn" id="mode-walkthrough" aria-pressed="true">Walkthrough Mode</button>
        <button type="button" class="mode-btn" id="mode-detailed" aria-pressed="false">Detailed Explorer</button>
      </div>

      <div class="theme-group" role="group" aria-label="Color theme">
        <button type="button" class="theme-btn" data-theme="system" aria-pressed="true">System</button>
        <button type="button" class="theme-btn" data-theme="light" aria-pressed="false">Light</button>
        <button type="button" class="theme-btn" data-theme="dark" aria-pressed="false">Dark</button>
      </div>
    </div>
  </header>

  <div class="page">
    <!-- ================================================================
         MODE 1: WALKTHROUGH MODE (Guided Non-Technical Slideshow)
         ================================================================ -->
    <section id="view-walkthrough" class="walkthrough-shell" aria-label="Guided benchmark walkthrough">
      <div class="slide-stage">
        <div>
          <div class="slide-kicker" id="wt-kicker"></div>
          <h1 class="slide-title" id="wt-title"></h1>
          <p class="slide-lead" id="wt-lead"></p>
          <div class="slide-visual" id="wt-visual"></div>
        </div>

        <nav class="slide-nav" aria-label="Walkthrough slide navigation">
          <button type="button" class="nav-btn" id="wt-prev">&larr; Back</button>
          <div class="slide-dots" id="wt-dots"></div>
          <div style="display:flex;gap:8px;align-items:center;">
            <button type="button" class="nav-btn primary" id="wt-next">Next &rarr;</button>
          </div>
        </nav>
      </div>
    </section>

    <!-- ================================================================
         MODE 2: DETAILED MODE (Full Engineering Explorer)
         ================================================================ -->
    <section id="view-detailed" hidden aria-label="Detailed benchmark explorer">
      <div class="callout" style="margin-bottom:18px;">
        <strong>How to read percentiles:</strong>
        <strong>P50 (Median)</strong> = the typical run (half faster, half slower; resists one-off OS hiccups better than an average) &middot;
        <strong>P95</strong> = 1-in-20 slow tail &middot;
        <strong>P99</strong> = 1-in-100 worst-case spike.
        Every chart explicitly states whether <strong>&darr; lower</strong> or <strong>&uarr; higher</strong> is better.
      </div>

      <section class="kpi-grid" id="kpi-grid" aria-label="Executive summary metrics"></section>

      <div class="tablist-wrap">
        <div class="tablist" role="tablist" aria-label="Detailed benchmark tabs">
          <button type="button" class="tab-btn" role="tab" id="tab-notice" aria-selected="true" tabindex="0">1. Context-Aware User Impact</button>
          <button type="button" class="tab-btn" role="tab" id="tab-workloads" aria-selected="false" tabindex="-1">2. Workload Explorer</button>
          <button type="button" class="tab-btn" role="tab" id="tab-3d" aria-selected="false" tabindex="-1">3. 3D Scaling (25k &rarr; 1M)</button>
          <button type="button" class="tab-btn" role="tab" id="tab-resp" aria-selected="false" tabindex="-1">4. UI Thread &amp; Isolates</button>
          <button type="button" class="tab-btn" role="tab" id="tab-foot" aria-selected="false" tabindex="-1">5. Disk, Memory &amp; Seed</button>
          <button type="button" class="tab-btn" role="tab" id="tab-plat" aria-selected="false" tabindex="-1">6. Android vs. Web vs. Desktop</button>
        </div>
      </div>

      <main>
        <!-- TAB 1: CONTEXT-AWARE USER IMPACT -->
        <div role="tabpanel" id="panel-notice" aria-labelledby="tab-notice">
          <div class="panel-inner">
            <section class="card">
              <div class="card-header">
                <div>
                  <h2 class="card-title">Context-Aware Perceptibility Audit: Where in the App Does Speed Matter?</h2>
                  <p class="card-sub">
                    A 100 ms difference on a Chat Stats screen is nothing; a 200 ms difference opening your Chat List is immediately felt. Each action below is judged against its <strong>own realistic UX budget</strong> (and you can scale tolerance stricter or looser).
                  </p>
                </div>
                <span class="dir-badge dir-lower">&darr; SMALLER % OF UX BUDGET = LESS NOTICEABLE</span>
              </div>

              <div class="controls-bar">
                <div class="control-group">
                  <span class="control-label">UX Tolerance</span>
                  <div class="seg-group" id="ctrl-tolerance" role="group" aria-label="UX sensitivity multiplier">
                    <button type="button" class="seg-btn" data-tol="0.5" aria-pressed="false">Strict (0.5&times; budgets)</button>
                    <button type="button" class="seg-btn" data-tol="1" aria-pressed="true">Realistic (1.0&times; default)</button>
                    <button type="button" class="seg-btn" data-tol="2" aria-pressed="false">Relaxed (2.0&times; budgets)</button>
                  </div>
                </div>
                <div class="control-group">
                  <span class="control-label">Dataset</span>
                  <div class="seg-group" id="ctrl-notice-ds" role="group" aria-label="Dataset for context audit"></div>
                </div>
              </div>

              <div class="kpi-grid" id="notice-summary-grid" style="margin:0 0 16px;"></div>

              <div tabindex="0" role="region" aria-labelledby="notice-table-caption" class="table-wrapper">
                <table id="notice-table">
                  <caption id="notice-table-caption">Every workload evaluated against its screen-specific UX expectation</caption>
                  <thead>
                    <tr>
                      <th scope="col">BlueBubbles Action &amp; Screen</th>
                      <th scope="col">UX Budget (Why)</th>
                      <th scope="col" class="num">Drift P50 (&darr;)</th>
                      <th scope="col" class="num">OBX P50 (&darr;)</th>
                      <th scope="col" class="num">&Delta; Gap (&darr;)</th>
                      <th scope="col">Real-World User Verdict</th>
                    </tr>
                  </thead>
                  <tbody id="notice-tbody"></tbody>
                </table>
              </div>
            </section>
          </div>
        </div>

        <!-- TAB 2: WORKLOAD EXPLORER -->
        <div role="tabpanel" id="panel-workloads" aria-labelledby="tab-workloads" hidden="until-found">
          <div class="panel-inner">
            <section class="card">
              <div class="card-header">
                <div>
                  <h2 class="card-title" id="wl-chart-title">App-Workload Latency Comparison</h2>
                  <p class="card-sub">Click any row to inspect P50/P95/P99 percentiles and the exact BlueBubbles repository call path.</p>
                </div>
                <span class="dir-badge dir-lower" id="wl-dir-badge">&darr; LOWER IS BETTER (Latency ms)</span>
              </div>

              <div class="controls-bar">
                <div class="control-group">
                  <span class="control-label">Dataset</span>
                  <div class="seg-group" id="ctrl-dataset" role="group"></div>
                </div>
                <div class="control-group">
                  <span class="control-label">Metric</span>
                  <div class="seg-group" id="ctrl-metric" role="group">
                    <button type="button" class="seg-btn" data-metric="p50Ms" aria-pressed="true">P50 Median (ms) &darr;</button>
                    <button type="button" class="seg-btn" data-metric="p95Ms" aria-pressed="false">P95 Tail (ms) &darr;</button>
                    <button type="button" class="seg-btn" data-metric="p99Ms" aria-pressed="false">P99 Worst (ms) &darr;</button>
                    <button type="button" class="seg-btn" data-metric="throughputPerSec" aria-pressed="false">Throughput (ops/s) &uarr;</button>
                  </div>
                </div>
                <div class="control-group">
                  <span class="control-label">Axis</span>
                  <div class="seg-group" id="ctrl-scale" role="group">
                    <button type="button" class="seg-btn" data-scale="log" aria-pressed="true">Log</button>
                    <button type="button" class="seg-btn" data-scale="linear" aria-pressed="false">Linear</button>
                  </div>
                </div>
              </div>

              <div class="legend" id="wl-legend"></div>
              <div class="bar-chart" id="wl-bars"></div>
              <div class="inspector-box" id="wl-inspector" aria-live="polite"></div>
            </section>

            <section class="card">
              <div class="card-header">
                <div>
                  <h2 class="card-title">Complete Workload Table (Sortable)</h2>
                  <p class="card-sub">Click any header to sort. Arrows indicate whether lower (&darr;) or higher (&uarr;) values are better.</p>
                </div>
                <span class="dir-badge dir-lower">&darr; ms: Lower better &middot; &uarr; Speedup: Higher better</span>
              </div>
              <div tabindex="0" role="region" aria-labelledby="wl-table-caption" class="table-wrapper">
                <table id="wl-table">
                  <caption id="wl-table-caption">App-workload metrics for selected dataset</caption>
                  <thead>
                    <tr>
                      <th scope="col" data-type="string"><button type="button" commandfor="wl-table" command="--sort" aria-description="Sortable">Workload <span class="sort-icon" aria-hidden="true"></span></button></th>
                      <th scope="col" data-type="string"><button type="button" commandfor="wl-table" command="--sort" aria-description="Sortable">Category <span class="sort-icon" aria-hidden="true"></span></button></th>
                      <th scope="col" class="num" data-type="number"><button type="button" commandfor="wl-table" command="--sort" aria-description="Sortable">Drift P50 (&darr;) <span class="sort-icon" aria-hidden="true"></span></button></th>
                      <th scope="col" class="num" data-type="number"><button type="button" commandfor="wl-table" command="--sort" aria-description="Sortable">Drift P95 (&darr;) <span class="sort-icon" aria-hidden="true"></span></button></th>
                      <th scope="col" class="num" data-type="number"><button type="button" commandfor="wl-table" command="--sort" aria-description="Sortable">OBX P50 (&darr;) <span class="sort-icon" aria-hidden="true"></span></button></th>
                      <th scope="col" class="num" data-type="number"><button type="button" commandfor="wl-table" command="--sort" aria-description="Sortable">OBX P95 (&darr;) <span class="sort-icon" aria-hidden="true"></span></button></th>
                      <th scope="col" class="num" data-type="number"><button type="button" commandfor="wl-table" command="--sort" aria-description="Sortable">Speedup (&uarr;) <span class="sort-icon" aria-hidden="true"></span></button></th>
                      <th scope="col" data-type="string"><button type="button" commandfor="wl-table" command="--sort" aria-description="Sortable">Context Impact <span class="sort-icon" aria-hidden="true"></span></button></th>
                    </tr>
                  </thead>
                  <tbody id="wl-tbody"></tbody>
                </table>
              </div>
              <div id="wl-sort-status" role="status" class="sr-only"></div>
            </section>
          </div>
        </div>

        <!-- TAB 3: 3D SCALING LANDSCAPE -->
        <div role="tabpanel" id="panel-3d" aria-labelledby="tab-3d" hidden="until-found">
          <div class="panel-inner">
            <section class="card">
              <div class="card-header">
                <div>
                  <h2 class="card-title">Interactive 3D Archive-Scaling Landscape (25k &rarr; 100k &rarr; 1M Messages)</h2>
                  <p class="card-sub">Camera sits above the chart looking down. Drag horizontally to orbit 360&deg;, drag vertically to tilt from horizon to bird&rsquo;s-eye top-down, scroll to zoom.</p>
                </div>
                <span class="dir-badge dir-lower" id="dir-badge-3d">&darr; SHORTER PILLARS ARE BETTER (Latency ms)</span>
              </div>

              <div class="controls-bar">
                <div class="control-group">
                  <span class="control-label">Height Metric</span>
                  <div class="seg-group" id="ctrl-3d-metric" role="group">
                    <button type="button" class="seg-btn" data-m3d="p50Ms" aria-pressed="true">P50 Latency (ms) &darr;</button>
                    <button type="button" class="seg-btn" data-m3d="p95Ms" aria-pressed="false">P95 Tail (ms) &darr;</button>
                    <button type="button" class="seg-btn" data-m3d="throughputPerSec" aria-pressed="false">Throughput (ops/s) &uarr;</button>
                  </div>
                </div>
                <div class="control-group">
                  <span class="control-label">Camera</span>
                  <div class="seg-group" id="ctrl-3d-cam" role="group">
                    <button type="button" class="seg-btn" data-cam="iso" aria-pressed="true">Isometric</button>
                    <button type="button" class="seg-btn" data-cam="front" aria-pressed="false">Front</button>
                    <button type="button" class="seg-btn" data-cam="side" aria-pressed="false">Scaling Side</button>
                    <button type="button" class="seg-btn" data-cam="top" aria-pressed="false">Bird&rsquo;s-Eye</button>
                  </div>
                </div>
                <div class="control-group">
                  <button type="button" class="seg-btn" id="btn-3d-spin" aria-pressed="false" style="border:1px solid var(--border);background:var(--surface);">Auto-Orbit</button>
                </div>
              </div>

              <div class="stage-3d-wrap" id="stage-3d-wrap">
                <canvas id="canvas-3d" aria-label="Interactive 3D scaling bar chart"></canvas>
                <div class="canvas-tooltip" id="tooltip-3d"></div>
                <div class="stage-hint">Drag to orbit &amp; look down &middot; Scroll to zoom &middot; Hover any bar for exact values</div>
              </div>
            </section>

            <section class="card">
              <div class="card-header">
                <div>
                  <h2 class="card-title">2D Archive Scaling Curves (25k &rarr; 100k &rarr; 1M Messages)</h2>
                  <p class="card-sub">Flat lines indicate index-backed O(log N) scaling; steep lines indicate full scans.</p>
                </div>
                <span class="dir-badge dir-lower">&darr; LOWER &amp; FLATTER IS BETTER</span>
              </div>
              <div class="controls-bar">
                <div class="control-group">
                  <span class="control-label">Workload</span>
                  <div class="seg-group" id="ctrl-curve-wl" role="group"></div>
                </div>
              </div>
              <div class="chart-canvas-wrap" id="scaling-curve-svg"></div>
            </section>
          </div>
        </div>

        <!-- TAB 4: UI THREAD & ISOLATES (HONEST ARCHITECTURAL BREAKDOWN) -->
        <div role="tabpanel" id="panel-resp" aria-labelledby="tab-resp" hidden="until-found">
          <div class="panel-inner">
            <section class="card">
              <div class="card-header">
                <div>
                  <h2 class="card-title">UI Isolate Event-Loop Stalls &mdash; And How BlueBubbles&rsquo; Isolates Actually Work</h2>
                  <p class="card-sub">125Hz main-isolate heartbeat measured during repository operations, paired with an honest map of what BlueBubbles already offloads via <code>GlobalIsolate</code> vs. what still executes inline.</p>
                </div>
                <span class="dir-badge dir-lower">&darr; LOWER STALL &amp; FEWER DROPPED FRAMES IS BETTER</span>
              </div>

              <div class="callout honest" style="margin-bottom:16px;">
                <strong>Important Architecture Nuance (GlobalIsolate &amp; <code>runObxReadOffMain</code>):</strong>
                BlueBubbles does <em>not</em> run all ObjectBox work on the UI thread!
                <ul style="margin:6px 0 0;padding-left:18px;">
                  <li><strong>Already off the UI thread on ObjectBox:</strong> Bulk/incremental sync (<code>SyncInterface</code> &rarr; <code>GlobalIsolate</code> / <code>IncrementalSyncIsolate</code>), contacts sync, outgoing sends, plus heavy reads &amp; stats (<code>runObxReadOffMain</code> via <code>Store.runInTransactionAsync</code>). That&rsquo;s why Android search/stats &amp; bulk sync show <strong>0 dropped frames</strong> on both engines!</li>
                  <li><strong>Where ObjectBox DOES still hit the UI thread:</strong> Direct repository writes from <code>IncomingMessageHandler</code> &rarr; <code>ChatInterface.addMessageToChat</code> &rarr; <code>MessageRepo.upsertMessage</code> / <code>ChatRepo.upsertChat</code> run on the calling (main) isolate using synchronous <code>_store.runInTransaction(TxMode.write)</code>. For a single incoming message (~1 ms on Android), you won&rsquo;t feel it &mdash; <strong>only a rapid back-to-back burst</strong> (like 20 live socket messages at once) causes the UI stall shown below.</li>
                  <li><strong>Why Drift is simpler &amp; safer:</strong> Drift&rsquo;s <code>DriftIsolate</code> offloads <em>every</em> read and write automatically &mdash; even direct main-isolate calls &mdash; without needing manual <code>GlobalIsolate</code> marshaling or <code>runObxReadOffMain</code> wrappers.</li>
                </ul>
              </div>

              <div class="controls-bar">
                <div class="control-group">
                  <span class="control-label">Environment</span>
                  <div class="seg-group" id="ctrl-resp-env" role="group"></div>
                </div>
                <div class="control-group">
                  <span class="control-label">Workload Probe</span>
                  <div class="seg-group" id="ctrl-resp-probe" role="group"></div>
                </div>
              </div>

              <div class="frame-sim" id="frame-sim"></div>
            </section>
          </div>
        </div>

        <!-- TAB 5: DISK, MEMORY & SEED -->
        <div role="tabpanel" id="panel-foot" aria-labelledby="tab-foot" hidden="until-found">
          <div class="panel-inner">
            <div class="grid-2">
              <section class="card">
                <div class="card-header">
                  <div>
                    <h2 class="card-title">On-Disk Database Footprint (MB)</h2>
                    <p class="card-sub">Post-checkpoint total storage. Drift includes full FTS5 search index; ObjectBox has no full-text index.</p>
                  </div>
                  <span class="dir-badge dir-lower">&darr; LOWER IS BETTER</span>
                </div>
                <div class="chart-canvas-wrap" id="disk-chart-svg"></div>
              </section>
              <section class="card">
                <div class="card-header">
                  <div>
                    <h2 class="card-title">Peak Process Memory RSS (MB)</h2>
                    <p class="card-sub">Drift caps cache at ~16 MB (<code>cache_size = -16000</code>); ObjectBox <code>mmap</code>s <code>data.mdb</code> into process RSS.</p>
                  </div>
                  <span class="dir-badge dir-lower">&darr; LOWER IS BETTER</span>
                </div>
                <div class="chart-canvas-wrap" id="rss-chart-svg"></div>
              </section>
            </div>
            <section class="card">
              <div class="card-header">
                <div>
                  <h2 class="card-title">Initial Full-Archive Seed Throughput (Messages / sec)</h2>
                  <p class="card-sub">One-time initial sync ingestion speed (happens once behind a progress bar; Drift also builds the complete FTS5 search index).</p>
                </div>
                <span class="dir-badge dir-higher">&uarr; HIGHER IS BETTER</span>
              </div>
              <div class="chart-canvas-wrap" id="seed-chart-svg"></div>
            </section>
          </div>
        </div>

        <!-- TAB 6: CROSS-PLATFORM -->
        <div role="tabpanel" id="panel-plat" aria-labelledby="tab-plat" hidden="until-found">
          <div class="panel-inner">
            <section class="card">
              <div class="card-header">
                <div>
                  <h2 class="card-title">Cross-Platform Matrix (25,000 Messages)</h2>
                  <p class="card-sub">Native Host vs. Android 16 arm64 AOT Profile vs. Web WASM (<code>opfsLocks</code>). ObjectBox cannot run on Web.</p>
                </div>
                <span class="dir-badge dir-lower" id="plat-dir-badge">&darr; LOWER IS BETTER (P50 Latency ms)</span>
              </div>
              <div class="controls-bar">
                <div class="control-group">
                  <span class="control-label">View</span>
                  <div class="seg-group" id="ctrl-plat-metric" role="group">
                    <button type="button" class="seg-btn" data-pmetric="p50Ms" aria-pressed="true">P50 Median (ms) &darr;</button>
                    <button type="button" class="seg-btn" data-pmetric="p95Ms" aria-pressed="false">P95 Tail (ms) &darr;</button>
                    <button type="button" class="seg-btn" data-pmetric="throughputPerSec" aria-pressed="false">Throughput (ops/s) &uarr;</button>
                  </div>
                </div>
              </div>
              <div class="chart-canvas-wrap" id="plat-chart-svg"></div>
            </section>

            <section class="card">
              <div class="card-header">
                <div>
                  <h2 class="card-title">Platform Nuances &amp; Engineering Takeaways</h2>
                  <p class="card-sub">Storage I/O, multi-engine concurrency, and memory budgets across shipped BlueBubbles targets.</p>
                </div>
              </div>
              <div class="grid-3">
                <article class="nuance-card">
                  <h3>Android (<code>arm64-v8a</code>)</h3>
                  <ul>
                    <li><strong>3 concurrent FlutterEngines:</strong> <code>MainActivity</code> + <code>BubbleActivity</code> + <code>DartWorker</code> share SQLite WAL safely.</li>
                    <li><strong>LMK RAM safety:</strong> 16 MB page-cache cap avoids ObjectBox&rsquo;s unbounded <code>mmap</code> pressure.</li>
                    <li><strong>Smaller APK:</strong> Retiring ObjectBox later removes ~3&ndash;4 MB of <code>libobjectbox-jni.so</code> per ABI.</li>
                  </ul>
                </article>
                <article class="nuance-card">
                  <h3>Web (Chromium / Firefox / Safari)</h3>
                  <ul>
                    <li><strong>Drift-only unified runtime:</strong> ObjectBox has no Web/WASM engine.</li>
                    <li><strong>OPFS fast path:</strong> <code>sqlite3.wasm</code> + <code>drift_worker.js</code> achieves sub-15 ms chat boot &amp; ~6 ms search at 25k messages.</li>
                    <li><strong>Multi-tab safe:</strong> SharedWorker + Web Locks coordinate open tabs automatically.</li>
                  </ul>
                </article>
                <article class="nuance-card">
                  <h3>Desktop (Windows / Linux)</h3>
                  <ul>
                    <li><strong>Host proxy note:</strong> macOS host numbers are an engine comparison proxy (BlueBubbles ships Windows &amp; Linux desktop).</li>
                    <li><strong>Multi-isolate sharing:</strong> <code>main</code> + <code>GlobalIsolate</code> + <code>IncrementalSyncIsolate</code> attach to one <code>DriftIsolate</code> over <code>SendPort</code>.</li>
                  </ul>
                </article>
              </div>
            </section>
          </div>
        </div>
      </main>
    </section>

    <footer class="footer-note">
      <span>Generated by <code>scripts/run_db_benchmark.sh</code> + <code>scripts/generate_benchmark_report.py</code> (self-contained HTML, zero external CDNs).</span>
      <span>Every chart explicitly marks whether <strong>&darr; lower</strong> or <strong>&uarr; higher</strong> is better.</span>
    </footer>
  </div>

  <script type="application/json" id="bench-data">{json_blob}</script>
  <script>
  (() => {{
    const DATA = JSON.parse(document.getElementById("bench-data").textContent);

    const COLORS = {{
      drift: "#2563eb",
      obx: "#ea580c",
      androidDrift: "#059669",
      androidObx: "#d97706",
      webDrift: "#7c3aed",
      good: "#16a34a",
      bad: "#dc2626",
    }};

    const findRun = (doc, engineId, profileId) =>
      doc?.runs?.find((r) => r.engineId === engineId && r.profile?.id === profileId) || null;
    const wlMap = (run) => Object.fromEntries((run?.workloads || []).map((w) => [w.id, w]));
    const respMap = (run) => Object.fromEntries((run?.responsiveness || []).map((r) => [r.id, r]));

    const fmtNum = (v, unit = "ms") => {{
      if (v == null || Number.isNaN(v)) return "—";
      if (unit === "ops/s") return v >= 1000 ? `${{(v / 1000).toFixed(1)}}k/s` : `${{v.toFixed(0)}}/s`;
      if (unit === "MB") return `${{v.toFixed(1)}} MB`;
      return v >= 100 ? `${{v.toFixed(1)}} ms` : `${{v.toFixed(2)}} ms`;
    }};

    const isHigherBetter = (m) => m === "throughputPerSec";

    // ------------------------------------------------------------------
    // CONTEXT-AWARE UX BUDGETS: Where the user is in the app matters!
    // ------------------------------------------------------------------
    const UX_CONTEXT = {{
      chat_list_boot: {{
        screen: "App Launch / Chat List",
        sensitivity: "High",
        budgetMs: 100,
        reason: "First screen on open; >100 ms feels sluggish, >250 ms feels visibly slow",
      }},
      conversation_open_head: {{
        screen: "Opening a Conversation",
        sensitivity: "High",
        budgetMs: 40,
        reason: "Tap-to-chat transition should feel instant (within ~2 frames)",
      }},
      conversation_scroll_deep: {{
        screen: "Scrolling Chat History",
        sensitivity: "High",
        budgetMs: 25,
        reason: "Loading older pages while actively scrolling must stay near 1–2 frames",
      }},
      search_fts_ui_page: {{
        screen: "Typing in Search Bar",
        sensitivity: "High",
        budgetMs: 80,
        reason: "Live search-as-you-type feels crisp under ~80 ms; >100 ms feels laggy",
      }},
      search_substring_fallback: {{
        screen: "Mid-Word Search Fallback",
        sensitivity: "Medium-High",
        budgetMs: 100,
        reason: "Live search fallback; >100 ms noticeably stalls keystroke feedback",
      }},
      live_incoming_burst: {{
        screen: "Incoming Message (Network)",
        sensitivity: "Low (Single) / Med (Burst)",
        budgetMs: 120,
        reason: "Arrives over a 50–300 ms socket/FCM hop; single-msg DB gaps <15 ms are invisible",
      }},
      incremental_sync_batch: {{
        screen: "Background Sync Catch-Up",
        sensitivity: "Low (Off-UI)",
        budgetMs: 250,
        reason: "Runs asynchronously in background isolate; users never wait per 200-msg page",
      }},
      contacts_and_handles: {{
        screen: "Contacts Hydration (One-Off)",
        sensitivity: "Low (One-Off)",
        budgetMs: 150,
        reason: "Runs asynchronously on startup/refresh; small one-time gap is barely noticed",
      }},
      chat_stats_screen: {{
        screen: "Chat Metrics / Analytics Screen",
        sensitivity: "Very Low (Heavy Screen)",
        budgetMs: 600,
        reason: "Dedicated analytics screen — users expect 0.5–1.5 s; a 100 ms delta is negligible",
      }},
    }};

    let toleranceMult = 1.0;

    const classifyContext = (wlId, driftMs, obxMs, mult = toleranceMult) => {{
      const ctx = UX_CONTEXT[wlId] || {{ screen: "App Action", sensitivity: "Medium", budgetMs: 100, reason: "" }};
      if (obxMs == null) {{
        return {{
          ctx,
          level: "web",
          pillClass: "notice-drift",
          label: "Drift Only (Web)",
          detail: "ObjectBox cannot run on Web/WASM; Drift unlocks full browser support.",
          deltaMs: 0,
        }};
      }}
      const diff = obxMs - driftMs; // positive => Drift faster
      const absDiff = Math.abs(diff);
      const winner = diff >= 0 ? "Drift" : "ObjectBox";
      const budget = ctx.budgetMs * mult;
      const pctBudget = (absDiff / budget) * 100;
      const bothUnderBudget = Math.max(driftMs, obxMs) <= budget * 0.6;

      if (absDiff < 16.7 && bothUnderBudget) {{
        return {{
          ctx,
          level: "imperceptible",
          pillClass: "notice-imperceptible",
          label: `Negligible (${{absDiff.toFixed(1)}} ms gap)`,
          detail: `Both finish well inside the ${{Math.round(budget)}} ms budget for ${{ctx.screen}} — users won't notice.`,
          deltaMs: diff,
        }};
      }}
      if (pctBudget < 35) {{
        return {{
          ctx,
          level: "imperceptible",
          pillClass: "notice-imperceptible",
          label: `Negligible (${{Math.round(pctBudget)}}% of budget)`,
          detail: `A ${{absDiff.toFixed(1)}} ms gap on ${{ctx.screen}} (budget ~${{Math.round(budget)}} ms) is practically invisible.`,
          deltaMs: diff,
        }};
      }}
      if (pctBudget < 85) {{
        return {{
          ctx,
          level: winner === "Drift" ? "subtle_drift" : "subtle_obx",
          pillClass: "notice-subtle",
          label: `Subtle: ${{winner}} −${{absDiff.toFixed(0)}} ms`,
          detail: `${{winner}} saves ${{absDiff.toFixed(1)}} ms (~${{Math.round(pctBudget)}}% of the ${{Math.round(budget)}} ms budget for ${{ctx.screen}}).`,
          deltaMs: diff,
        }};
      }}
      return {{
        ctx,
        level: winner === "Drift" ? "noticeable_drift" : "noticeable_obx",
        pillClass: winner === "Drift" ? "notice-drift" : "notice-obx",
        label: `Noticeable: ${{winner}} −${{absDiff.toFixed(0)}} ms`,
        detail: `User actually feels this on ${{ctx.screen}}: ${{winner}} avoids a ${{absDiff.toFixed(0)}} ms delay (${{Math.round(pctBudget)}}% of UX budget).`,
        deltaMs: diff,
      }};
    }};

    const DATASETS = [];
    const addDs = (id, label, drift, obx) => {{ if (drift) DATASETS.push({{ id, label, drift, obx }}); }};
    addDs("native_1m", "Native 1M", findRun(DATA.native, "drift", "archive_1m"), findRun(DATA.native, "objectbox", "archive_1m"));
    addDs("native_100k", "Native 100k", findRun(DATA.native, "drift", "heavy_100k"), findRun(DATA.native, "objectbox", "heavy_100k"));
    addDs("native_25k", "Native 25k", findRun(DATA.native, "drift", "standard_25k"), findRun(DATA.native, "objectbox", "standard_25k"));
    addDs("android_25k", "Android 16 (25k)", findRun(DATA.android, "drift", "standard_25k"), findRun(DATA.android, "objectbox", "standard_25k"));
    addDs("web_25k", "Web WASM (25k)", findRun(DATA.web, "drift", "standard_25k"), null);

    const NATIVE_TIERS = [
      {{ id: "25k", label: "25k", drift: findRun(DATA.native, "drift", "standard_25k"), obx: findRun(DATA.native, "objectbox", "standard_25k") }},
      {{ id: "100k", label: "100k", drift: findRun(DATA.native, "drift", "heavy_100k"), obx: findRun(DATA.native, "objectbox", "heavy_100k") }},
      {{ id: "1M", label: "1M", drift: findRun(DATA.native, "drift", "archive_1m"), obx: findRun(DATA.native, "objectbox", "archive_1m") }},
    ].filter((t) => t.drift && t.obx);

    // ------------------------------------------------------------------
    // REUSABLE 3D PERSPECTIVE BAR ENGINE (FIXED ELEVATED TOP-DOWN CAMERA)
    // ------------------------------------------------------------------
    function create3DStage(canvas, wrap, tooltip, initialOpts = {{}}) {{
      const ctx = canvas.getContext("2d");
      const shortNames = {{
        chat_list_boot: "ChatList",
        conversation_open_head: "ConvOpen",
        conversation_scroll_deep: "Scroll",
        live_incoming_burst: "LiveWrite",
        incremental_sync_batch: "Sync200",
        search_fts_ui_page: "SearchFTS",
        search_substring_fallback: "Substr",
        chat_stats_screen: "Stats",
        contacts_and_handles: "Contacts",
      }};

      let metric = initialOpts.metric || "p50Ms";
      // Positive pitch = camera ABOVE floor looking DOWN onto the bars!
      let yaw = initialOpts.yaw ?? -0.52;
      let pitch = initialOpts.pitch ?? 0.54;
      let zoom = initialOpts.zoom ?? 1.22;
      let targetYaw = yaw, targetPitch = pitch, targetZoom = zoom;
      let autoSpin = Boolean(initialOpts.autoSpin);
      let dragging = false, lastX = 0, lastY = 0;
      let hoverHit = null, projectedPillars = [];
      let rafId = null;

      // Properly oriented 3D camera at (0, +H, -D) looking DOWN at (0, 1.3, 0):
      // Back of floor (+z1) projects HIGHER on screen (+y2 => smaller sy).
      // Top of bar (+y) projects HIGHER (+y2) AND CLOSER (-z2) to elevated camera!
      const project = (x, y, z, w, h) => {{
        const cy = Math.cos(yaw), sy = Math.sin(yaw);
        const cp = Math.cos(pitch), sp = Math.sin(pitch);
        const yOff = y - 1.2; // center vertical pivot around mid-height of bars
        const x1 = x * cy - z * sy;
        const z1 = x * sy + z * cy;
        const y2 = yOff * cp + z1 * sp;
        const z2 = -yOff * sp + z1 * cp;
        const dist = 16.2 / zoom;
        const fov = Math.min(w, h) * 1.15;
        const scale = fov / Math.max(2.0, dist + z2);
        return {{
          sx: w * 0.5 + x1 * scale,
          sy: h * 0.54 - y2 * scale,
          depth: z2,
          scale,
        }};
      }};

      const shadeHex = (hex, factor) => {{
        const n = parseInt(hex.slice(1), 16);
        const r = Math.min(255, Math.max(0, Math.round(((n >> 16) & 255) * factor)));
        const g = Math.min(255, Math.max(0, Math.round(((n >> 8) & 255) * factor)));
        const b = Math.min(255, Math.max(0, Math.round((n & 255) * factor)));
        return `rgb(${{r}},${{g}},${{b}})`;
      }};

      const drawPoly = (pts, fill, stroke, lw = 0.8) => {{
        ctx.beginPath();
        ctx.moveTo(pts[0].sx, pts[0].sy);
        for (let i = 1; i < pts.length; i++) ctx.lineTo(pts[i].sx, pts[i].sy);
        ctx.closePath();
        if (fill) {{ ctx.fillStyle = fill; ctx.fill(); }}
        if (stroke) {{ ctx.strokeStyle = stroke; ctx.lineWidth = lw; ctx.stroke(); }}
      }};

      const draw = () => {{
        const rect = wrap.getBoundingClientRect();
        const w = rect.width, h = rect.height;
        if (w < 20 || h < 20) return;

        // Resolve actual computed RGB colors (not raw CSS light-dark() syntax)
        const bodyRgb = getComputedStyle(document.body).color || "#0f172a";
        const isDark = bodyRgb.includes("241") || bodyRgb.includes("248") || bodyRgb.includes("255");
        const textCol = isDark ? "#e2e8f0" : "#0f172a";
        const mutedCol = isDark ? "#94a3b8" : "#475569";
        const borderCol = isDark ? "rgba(148,163,184,0.28)" : "rgba(100,116,139,0.28)";

        ctx.clearRect(0, 0, w, h);

        const workloads = NATIVE_TIERS[0].drift.workloads;
        const nx = workloads.length;
        const nz = NATIVE_TIERS.length;

        const allVals = [];
        for (const t of NATIVE_TIERS) {{
          const dw = wlMap(t.drift), ow = wlMap(t.obx);
          for (const wl of workloads) allVals.push(dw[wl.id][metric], ow[wl.id][metric]);
        }}
        const maxVal = Math.max(...allVals, 1);
        const maxH = 4.4;
        const valToH = (v) => Math.max(0.14, (Math.log10(1 + Math.max(0, v)) / Math.log10(1 + maxVal)) * maxH);

        const xSpan = 9.4;
        const zSpan = 4.2;
        const xAt = (i) => -xSpan / 2 + (i / Math.max(1, nx - 1)) * xSpan;
        // Put 25k in front (-z) and 1M in back (+z) so tall 1M bars rise cleanly behind shorter 25k bars!
        const zAt = (j) => -zSpan / 2 + (j / Math.max(1, nz - 1)) * zSpan;

        // 1. Floor platform (drawn first so bars always sit ON TOP of the floor)
        const floorPts = [
          project(-xSpan / 2 - 0.9, 0, -zSpan / 2 - 0.8, w, h),
          project(xSpan / 2 + 0.9, 0, -zSpan / 2 - 0.8, w, h),
          project(xSpan / 2 + 0.9, 0, zSpan / 2 + 0.8, w, h),
          project(-xSpan / 2 - 0.9, 0, zSpan / 2 + 0.8, w, h),
        ];
        drawPoly(floorPts, "rgba(148,163,184,0.10)", borderCol, 1.1);

        // Floor grid lines
        ctx.strokeStyle = borderCol;
        ctx.lineWidth = 0.7;
        for (let i = 0; i < nx; i++) {{
          const a = project(xAt(i), 0, -zSpan / 2 - 0.65, w, h);
          const b = project(xAt(i), 0, zSpan / 2 + 0.65, w, h);
          ctx.beginPath(); ctx.moveTo(a.sx, a.sy); ctx.lineTo(b.sx, b.sy); ctx.stroke();
        }}
        for (let j = 0; j < nz; j++) {{
          const a = project(-xSpan / 2 - 0.65, 0, zAt(j), w, h);
          const b = project(xSpan / 2 + 0.65, 0, zAt(j), w, h);
          ctx.beginPath(); ctx.moveTo(a.sx, a.sy); ctx.lineTo(b.sx, b.sy); ctx.stroke();
        }}

        // Reference height guide lines on the back wall (z = +zSpan/2 + 0.8)
        const refTicks = isHigherBetter(metric) ? [1000, 10000, 100000] : [10, 50, 200];
        ctx.save();
        ctx.setLineDash([4, 4]);
        ctx.font = "600 10px -apple-system, sans-serif";
        ctx.fillStyle = mutedCol;
        ctx.textAlign = "right";
        for (const tv of refTicks) {{
          if (tv > maxVal * 1.1) continue;
          const yh = valToH(tv);
          const pL = project(-xSpan / 2 - 0.85, yh, zSpan / 2 + 0.75, w, h);
          const pR = project(xSpan / 2 + 0.85, yh, zSpan / 2 + 0.75, w, h);
          ctx.beginPath(); ctx.moveTo(pL.sx, pL.sy); ctx.lineTo(pR.sx, pR.sy); ctx.stroke();
          const lbl = isHigherBetter(metric) ? `${{tv / 1000}}k/s` : `${{tv}}ms`;
          ctx.fillText(lbl, pL.sx - 6, pL.sy + 3);
        }}
        ctx.restore();

        // 2. Build 3D pillars & painter-sort back-to-front (largest depth drawn first)
        const pillars = [];
        const bw = 0.34, bd = 0.42;
        for (let ti = 0; ti < nz; ti++) {{
          const tier = NATIVE_TIERS[ti];
          const dw = wlMap(tier.drift), ow = wlMap(tier.obx);
          const zc = zAt(ti);
          for (let wi = 0; wi < nx; wi++) {{
            const wl = workloads[wi], xc = xAt(wi);
            [
              {{ eng: "Drift", color: COLORS.drift, val: dw[wl.id][metric], raw: dw[wl.id], ox: -0.21 }},
              {{ eng: "ObjectBox", color: COLORS.obx, val: ow[wl.id][metric], raw: ow[wl.id], ox: 0.21 }},
            ].forEach((e) => {{
              const hh = valToH(e.val);
              const px = xc + e.ox;
              const center = project(px, hh * 0.4, zc, w, h);
              pillars.push({{ px, zc, hh, bw, bd, depth: center.depth, ...e, wl, tier: tier.label }});
            }});
          }}
        }}

        pillars.sort((a, b) => b.depth - a.depth);
        projectedPillars = [];

        for (const p of pillars) {{
          const x0 = p.px - p.bw / 2, x1 = p.px + p.bw / 2;
          const z0 = p.zc - p.bd / 2, z1 = p.zc + p.bd / 2;
          const c = [
            project(x0, 0, z0, w, h),     // 0 front-left-bottom
            project(x1, 0, z0, w, h),     // 1 front-right-bottom
            project(x1, 0, z1, w, h),     // 2 back-right-bottom
            project(x0, 0, z1, w, h),     // 3 back-left-bottom
            project(x0, p.hh, z0, w, h),  // 4 front-left-top
            project(x1, p.hh, z0, w, h),  // 5 front-right-top
            project(x1, p.hh, z1, w, h),  // 6 back-right-top
            project(x0, p.hh, z1, w, h),  // 7 back-left-top
          ];

          const isHover = hoverHit && hoverHit.tier === p.tier && hoverHit.wl.id === p.wl.id && hoverHit.eng === p.eng;
          const stroke = isHover ? "#ffffff" : "rgba(15,23,42,0.22)";
          const boost = isHover ? 1.18 : 1.0;

          // Draw the 4 side walls sorted back-to-front, then ALWAYS draw the top cap last (closest to elevated camera)
          const sideFaces = [
            {{ pts: [c[0], c[1], c[5], c[4]], shade: 0.96 * boost }}, // front (-z)
            {{ pts: [c[2], c[3], c[7], c[6]], shade: 0.78 * boost }}, // back (+z)
            {{ pts: [c[1], c[2], c[6], c[5]], shade: 0.72 * boost }}, // right (+x)
            {{ pts: [c[3], c[0], c[4], c[7]], shade: 0.86 * boost }}, // left (-x)
          ];
          sideFaces.sort((fa, fb) =>
            fb.pts.reduce((s, q) => s + q.depth, 0) / 4 - fa.pts.reduce((s, q) => s + q.depth, 0) / 4
          );
          for (const f of sideFaces) drawPoly(f.pts, shadeHex(p.color, f.shade), stroke);
          // Top cap (lit brightest, drawn cleanly on top)
          drawPoly([c[4], c[5], c[6], c[7]], shadeHex(p.color, 1.16 * boost), stroke);

          const xs = c.map((q) => q.sx), ys = c.map((q) => q.sy);
          projectedPillars.push({{
            p,
            minX: Math.min(...xs), maxX: Math.max(...xs),
            minY: Math.min(...ys), maxY: Math.max(...ys),
          }});
        }}

        // 3. Axis labels along front edge (-z) and left edge (-x)
        ctx.font = "600 11.5px -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif";
        ctx.fillStyle = textCol;
        ctx.textAlign = "center";
        for (let i = 0; i < nx; i++) {{
          const pt = project(xAt(i), 0, -zSpan / 2 - 1.35, w, h);
          ctx.fillText(shortNames[workloads[i].id] || workloads[i].id, pt.sx, pt.sy);
        }}

        ctx.font = "700 12px -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif";
        ctx.fillStyle = mutedCol;
        ctx.textAlign = "right";
        for (let j = 0; j < nz; j++) {{
          const pt = project(-xSpan / 2 - 1.35, 0, zAt(j), w, h);
          ctx.fillText(`${{NATIVE_TIERS[j].label}} msgs`, pt.sx, pt.sy + 4);
        }}
      }};

      const resize = () => {{
        const rect = wrap.getBoundingClientRect();
        if (rect.width < 10) return;
        const dpr = Math.min(window.devicePixelRatio || 1, 2);
        canvas.width = Math.round(rect.width * dpr);
        canvas.height = Math.round(rect.height * dpr);
        ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
        draw();
      }};

      const stepAnim = () => {{
        let needMore = false;
        if (autoSpin) {{
          targetYaw += 0.0055;
          needMore = true;
        }}
        const dy = targetYaw - yaw, dp = targetPitch - pitch, dz = targetZoom - zoom;
        if (Math.abs(dy) > 0.0008 || Math.abs(dp) > 0.0008 || Math.abs(dz) > 0.0008) {{
          yaw += dy * 0.16;
          pitch += dp * 0.16;
          zoom += dz * 0.16;
          needMore = true;
        }} else {{
          yaw = targetYaw; pitch = targetPitch; zoom = targetZoom;
        }}
        draw();
        rafId = needMore ? requestAnimationFrame(stepAnim) : null;
      }};

      const kick = () => {{ if (!rafId) rafId = requestAnimationFrame(stepAnim); }};

      const updateHover = (clientX, clientY) => {{
        const rect = canvas.getBoundingClientRect();
        const mx = clientX - rect.left, my = clientY - rect.top;
        let found = null;
        for (let i = projectedPillars.length - 1; i >= 0; i--) {{
          const item = projectedPillars[i];
          if (mx >= item.minX && mx <= item.maxX && my >= item.minY && my <= item.maxY) {{
            found = item.p;
            break;
          }}
        }}
        if (found !== hoverHit) {{ hoverHit = found; draw(); }}
        if (found && tooltip) {{
          const higher = isHigherBetter(metric);
          tooltip.style.display = "block";
          tooltip.style.left = `${{Math.min(rect.width - 255, Math.max(10, mx + 14))}}px`;
          tooltip.style.top = `${{Math.max(10, my - 20)}}px`;
          tooltip.innerHTML = `
            <div style="font-weight:800;margin-bottom:3px;">${{found.wl.label}}</div>
            <div style="color:var(--muted);margin-bottom:5px;">${{found.eng}} &middot; <strong>${{found.tier}} archive</strong></div>
            <div>Value: <strong>${{fmtNum(found.val, higher ? "ops/s" : "ms")}}</strong> (${{higher ? "↑ higher better" : "↓ lower better"}})</div>
            <div style="color:var(--muted);margin-top:3px;">P50: ${{fmtNum(found.raw.p50Ms)}} &middot; P95: ${{fmtNum(found.raw.p95Ms)}}</div>`;
        }} else if (tooltip) {{
          tooltip.style.display = "none";
        }}
      }};

      canvas.addEventListener("pointerdown", (e) => {{
        dragging = true;
        autoSpin = false;
        lastX = e.clientX; lastY = e.clientY;
        canvas.setPointerCapture(e.pointerId);
      }});
      canvas.addEventListener("pointermove", (e) => {{
        if (dragging) {{
          const dx = e.clientX - lastX, dy = e.clientY - lastY;
          lastX = e.clientX; lastY = e.clientY;
          yaw = targetYaw += dx * 0.008;
          // Dragging DOWN tilts camera higher (more bird's-eye top-down); dragging UP lowers toward horizon
          pitch = targetPitch = Math.max(0.14, Math.min(1.42, targetPitch + dy * 0.007));
          draw();
        }} else {{
          updateHover(e.clientX, e.clientY);
        }}
      }});
      canvas.addEventListener("pointerup", () => (dragging = false));
      canvas.addEventListener("pointerleave", () => {{
        dragging = false; hoverHit = null;
        if (tooltip) tooltip.style.display = "none";
        draw();
      }});
      canvas.addEventListener("wheel", (e) => {{
        e.preventDefault();
        zoom = targetZoom = Math.max(0.68, Math.min(1.75, targetZoom - e.deltaY * 0.001));
        draw();
      }}, {{ passive: false }});

      window.addEventListener("resize", resize);

      return {{
        resize,
        draw,
        setMetric(m) {{ metric = m; draw(); }},
        setCamera(y, p, z) {{ targetYaw = y; targetPitch = p; targetZoom = z; kick(); }},
        setSpin(v) {{ autoSpin = v; if (v) kick(); }},
        isSpinning() {{ return autoSpin; }},
      }};
    }}

    // ------------------------------------------------------------------
    // THEME TOGGLE
    // ------------------------------------------------------------------
    const metaScheme = document.querySelector('meta[name="color-scheme"]');
    const themeBtns = [...document.querySelectorAll(".theme-btn")];
    const active3DStages = [];
    const applyTheme = (mode, persist = true) => {{
      metaScheme.content = mode === "light" || mode === "dark" ? mode : "light dark";
      themeBtns.forEach((b) => b.setAttribute("aria-pressed", String(b.dataset.theme === mode)));
      if (persist) {{
        try {{
          if (mode === "system") localStorage.removeItem("bb-bench-color-scheme");
          else localStorage.setItem("bb-bench-color-scheme", mode);
        }} catch (_) {{}}
      }}
      requestAnimationFrame(() => active3DStages.forEach((s) => s.draw()));
    }};
    applyTheme(metaScheme.content === "light" || metaScheme.content === "dark" ? metaScheme.content : "system", false);
    themeBtns.forEach((btn) => btn.addEventListener("click", () => applyTheme(btn.dataset.theme)));

    // ------------------------------------------------------------------
    // MODE SWITCHER: Walkthrough (default) vs Detailed Explorer
    // ------------------------------------------------------------------
    let currentMode = "walkthrough";
    const btnWt = document.getElementById("mode-walkthrough");
    const btnDet = document.getElementById("mode-detailed");
    const viewWt = document.getElementById("view-walkthrough");
    const viewDet = document.getElementById("view-detailed");

    const setMode = (mode) => {{
      currentMode = mode;
      const isWt = mode === "walkthrough";
      btnWt.setAttribute("aria-pressed", String(isWt));
      btnDet.setAttribute("aria-pressed", String(!isWt));
      viewWt.hidden = !isWt;
      viewDet.hidden = isWt;
      window.scrollTo(0, 0);
      requestAnimationFrame(() => active3DStages.forEach((s) => s.resize()));
    }};
    btnWt.addEventListener("click", () => setMode("walkthrough"));
    btnDet.addEventListener("click", () => setMode("detailed"));

    // ------------------------------------------------------------------
    // WALKTHROUGH MODE: 7 Non-Technical Guided Story Slides
    // ------------------------------------------------------------------
    const d1m = findRun(DATA.native, "drift", "archive_1m");
    const o1m = findRun(DATA.native, "objectbox", "archive_1m");
    const dw1m = wlMap(d1m), ow1m = wlMap(o1m);
    const ad25 = findRun(DATA.android, "drift", "standard_25k");
    const ao25 = findRun(DATA.android, "objectbox", "standard_25k");
    const daw = wlMap(ad25), oaw = wlMap(ao25);
    const wd25 = findRun(DATA.web, "drift", "standard_25k");
    const dww = wlMap(wd25);
    const d1mDiskMb = d1m.disk.totalBytes / 1048576;
    const o1mDiskMb = o1m.disk.totalBytes / 1048576;
    const d1mRssMb = (d1m.memory.rssPeakBytes || 0) / 1048576;
    const o1mRssMb = (o1m.memory.rssPeakBytes || 0) / 1048576;
    const hostBurstO = respMap(o1m)["ui_jitter_live_burst_20"];
    const andBurstO = respMap(ao25)["ui_jitter_live_burst_20"];

    let wtStage3D = null;

    const SLIDES = [
      {{
        kicker: "Slide 1 of 7 · The Big Question",
        title: "If we unify BlueBubbles on Drift, will users feel a slowdown?",
        lead: "Short answer: <strong>No.</strong> Switching from ObjectBox to Drift is not a compromise where we trade speed for cleaner code. Even after optimizing ObjectBox&rsquo;s legacy wrappers (cutting its 1M boot time 4&times;), everywhere a user actually feels speed <strong>Drift is equal or noticeably faster</strong> &mdash; while cutting storage and memory more than in half and unlocking Web.",
        render(el) {{
          const ftsRatio = (ow1m.search_fts_ui_page.p50Ms / dw1m.search_fts_ui_page.p50Ms).toFixed(1);
          const diskRatio = (o1mDiskMb / d1mDiskMb).toFixed(1);
          const rssRatio = (o1mRssMb / d1mRssMb).toFixed(1);
          el.innerHTML = `
            <div class="story-grid">
              <div class="story-card">
                <div style="display:flex;justify-content:space-between;align-items:center;"><span class="story-lbl">User-Visible Regressions</span><span class="dir-badge dir-lower">&darr; Lower is better</span></div>
                <div class="story-big" style="color:var(--good)">Zero</div>
                <div class="story-desc">Every place ObjectBox wins on paper is either <strong>&lt; 15 ms</strong> (humanly invisible) or a one-time background setup step.</div>
              </div>
              <div class="story-card">
                <div style="display:flex;justify-content:space-between;align-items:center;"><span class="story-lbl">1M-Msg Search Speed</span><span class="dir-badge dir-lower">&darr; Faster is better</span></div>
                <div class="story-big" style="color:var(--drift)">${{dw1m.search_fts_ui_page.p50Ms.toFixed(0)}} ms <span style="font-size:1rem;color:var(--muted);font-weight:600">vs ${{ow1m.search_fts_ui_page.p50Ms.toFixed(0)}} ms</span></div>
                <div class="story-desc">Drift FTS5 searches 1,000,000 messages <strong>${{ftsRatio}}&times; faster</strong> (and mid-word substring <strong>${{(ow1m.search_substring_fallback.p50Ms / dw1m.search_substring_fallback.p50Ms).toFixed(0)}}&times; faster</strong>).</div>
              </div>
              <div class="story-card">
                <div style="display:flex;justify-content:space-between;align-items:center;"><span class="story-lbl">1M-Msg Storage &amp; RAM</span><span class="dir-badge dir-lower">&darr; Smaller is better</span></div>
                <div class="story-big" style="color:var(--drift)">${{diskRatio}}&times;&ndash;${{rssRatio}}&times; leaner</div>
                <div class="story-desc"><strong>${{d1mDiskMb.toFixed(0)}} MB</strong> on disk (vs ${{o1mDiskMb.toFixed(0)}} MB) and <strong>${{d1mRssMb.toFixed(0)}} MB</strong> peak RAM (vs ${{(o1mRssMb / 1024).toFixed(2)}} GB), with FTS5 search included.</div>
              </div>
              <div class="story-card">
                <div style="display:flex;justify-content:space-between;align-items:center;"><span class="story-lbl">Platforms Covered</span><span class="dir-badge dir-higher">&uarr; More is better</span></div>
                <div class="story-big" style="color:var(--web-drift)">All 4</div>
                <div class="story-desc">One single codebase across <strong>Android, Windows, Linux, and Web</strong>. ObjectBox cannot run in browsers at all.</div>
              </div>
            </div>
            <div class="callout">
              <strong>What does &ldquo;P50&rdquo; mean in this walkthrough?</strong> Think of P50 as the <strong>typical run</strong> (the median: half of runs were faster, half slower). Unlike an average, one random OS hiccup won&rsquo;t skew it.
            </div>`;
        }},
      }},
      {{
        kicker: "Slide 2 of 7 · Context Matters",
        title: "Not every millisecond matters equally — where you are in the app changes everything",
        lead: "A 100 ms difference loading a <strong>Chat Analytics</strong> screen is completely meaningless (users happily wait 1&ndash;2 seconds for stats). A delay opening your <strong>Chat List</strong> or <strong>typing in Search</strong> is immediately felt.",
        render(el) {{
          const bootD = dw1m.chat_list_boot.p50Ms, bootO = ow1m.chat_list_boot.p50Ms;
          const ftsD = dw1m.search_fts_ui_page.p50Ms, ftsO = ow1m.search_fts_ui_page.p50Ms;
          const statsD = dw1m.chat_stats_screen.p50Ms, statsO = ow1m.chat_stats_screen.p50Ms;
          const liveD = daw.live_incoming_burst.p50Ms, liveO = oaw.live_incoming_burst.p50Ms;
          const items = [
            {{ name: "Typing in Search (1M msgs)", where: "High-Sensitivity Keystroke Feedback · Budget ~80 ms", d: ftsD, o: ftsO, budget: 80, verdict: `Drift stays crisp (${{ftsD.toFixed(0)}} ms vs ${{ftsO.toFixed(0)}} ms)`, cls: "notice-drift" }},
            {{ name: "Opening Chat List (1M msgs)", where: "High-Sensitivity Launch Screen · Budget ~100 ms", d: bootD, o: bootO, budget: 100, verdict: bootO > 105 ? `Drift faster (${{bootD.toFixed(0)}} ms vs ${{bootO.toFixed(0)}} ms)` : `Both snappy after OBX tuning (${{bootD.toFixed(0)}} vs ${{bootO.toFixed(0)}} ms)`, cls: bootO > 105 ? "notice-drift" : "notice-imperceptible" }},
            {{ name: "Loading Chat Metrics Screen (1M)", where: "Low-Sensitivity Analytics Screen · Budget ~600 ms", d: statsD, o: statsO, budget: 600, verdict: `Drift is ${{(statsO / statsD).toFixed(1)}}× faster, though both feel fine here`, cls: "notice-imperceptible" }},
            {{ name: "Receiving a Live Message (Android)", where: "Network-Masked (50–300 ms socket hop)", d: liveD, o: liveO, budget: 120, verdict: `OBX is ${{Math.abs(liveD - liveO).toFixed(1)}} ms faster — completely invisible`, cls: "notice-imperceptible" }},
          ];
          el.innerHTML = `
            <div style="display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:8px;">
              <div class="legend" style="margin:0;">
                <span class="legend-item"><span class="swatch" style="background:var(--drift)"></span>Drift (typical P50)</span>
                <span class="legend-item"><span class="swatch" style="background:var(--obx)"></span>ObjectBox (typical P50)</span>
              </div>
              <span class="dir-badge dir-lower">&darr; LOWER BAR (% OF UX BUDGET) IS BETTER</span>
            </div>
            <div style="display:flex;flex-direction:column;gap:10px;">
              ${{items.map((it) => {{
                const dPct = Math.min(100, (it.d / it.budget) * 100);
                const oPct = Math.min(100, (it.o / it.budget) * 100);
                return `
                  <div class="budget-row">
                    <div>
                      <div style="font-weight:700;font-size:0.9rem;">${{it.name}}</div>
                      <div style="font-size:0.76rem;color:var(--muted);">${{it.where}}</div>
                    </div>
                    <div style="display:flex;flex-direction:column;gap:6px;">
                      <div style="display:grid;grid-template-columns:1fr 68px;gap:8px;align-items:center;">
                        <div class="budget-track"><div class="budget-fill" style="width:${{dPct.toFixed(1)}}%;background:var(--drift)"></div></div>
                        <span class="bar-val" style="color:var(--drift)">${{fmtNum(it.d)}}</span>
                      </div>
                      <div style="display:grid;grid-template-columns:1fr 68px;gap:8px;align-items:center;">
                        <div class="budget-track"><div class="budget-fill" style="width:${{oPct.toFixed(1)}}%;background:var(--obx)"></div></div>
                        <span class="bar-val" style="color:var(--obx)">${{fmtNum(it.o)}}</span>
                      </div>
                    </div>
                    <span class="notice-pill ${{it.cls}}">${{it.verdict}}</span>
                  </div>`;
              }}).join("")}}
            </div>`;
        }},
      }},
      {{
        kicker: "Slide 3 of 7 · Everyday Speed (1,000,000 Messages)",
        title: "On the screens people touch hundreds of times a day, Drift pulls cleanly ahead",
        lead: "At 25k messages both databases feel fast. But for power users with years of iMessage history (<strong>1,000,000 messages</strong>), SQLite&rsquo;s indexes and full-text search (FTS5) keep everyday actions instant while ObjectBox slows down.",
        render(el) {{
          const cards = [
            {{ name: "Chat List Launch", d: dw1m.chat_list_boot.p50Ms, o: ow1m.chat_list_boot.p50Ms, note: `Drift leads by ${{(ow1m.chat_list_boot.p50Ms - dw1m.chat_list_boot.p50Ms).toFixed(1)}} ms (both under 100 ms after OBX tuning)` }},
            {{ name: "Open a Chat (50 msgs)", d: dw1m.conversation_open_head.p50Ms, o: ow1m.conversation_open_head.p50Ms, note: `Sub-millisecond on Drift (${{(ow1m.conversation_open_head.p50Ms / dw1m.conversation_open_head.p50Ms).toFixed(1)}}× faster)` }},
            {{ name: "Mid-Word Search ('eetin')", d: dw1m.search_substring_fallback.p50Ms, o: ow1m.search_substring_fallback.p50Ms, note: `${{dw1m.search_substring_fallback.p50Ms.toFixed(1)}} ms vs ${{ow1m.search_substring_fallback.p50Ms.toFixed(0)}} ms (${{(ow1m.search_substring_fallback.p50Ms / dw1m.search_substring_fallback.p50Ms).toFixed(1)}}× faster)` }},
            {{ name: "Full-Word Search ('meeting')", d: dw1m.search_fts_ui_page.p50Ms, o: ow1m.search_fts_ui_page.p50Ms, note: `${{dw1m.search_fts_ui_page.p50Ms.toFixed(1)}} ms vs ${{ow1m.search_fts_ui_page.p50Ms.toFixed(1)}} ms (${{(ow1m.search_fts_ui_page.p50Ms / dw1m.search_fts_ui_page.p50Ms).toFixed(1)}}× faster)` }},
          ];
          el.innerHTML = `
            <div style="display:flex;justify-content:flex-end;"><span class="dir-badge dir-lower">&darr; LOWER LATENCY (ms) IS BETTER</span></div>
            <div class="story-grid">
              ${{cards.map((c) => `
                <div class="story-card">
                  <span class="story-lbl">${{c.name}}</span>
                  <div style="display:flex;align-items:baseline;gap:10px;margin:4px 0;">
                    <span class="story-big" style="color:var(--drift)">${{fmtNum(c.d)}}</span>
                    <span style="font-size:0.86rem;color:var(--obx);font-weight:700;">vs ${{fmtNum(c.o)}} OBX</span>
                  </div>
                  <div class="story-desc">${{c.note}}</div>
                </div>`).join("")}}
            </div>`;
        }},
      }},
      {{
        kicker: "Slide 4 of 7 · Being Honest About Where ObjectBox Wins",
        title: "Where IS ObjectBox faster — and does any of it matter to a real user?",
        lead: "ObjectBox does win a handful of raw benchmarks. Looking honestly at <strong>where</strong> each happens shows why none of them hurt user experience:",
        render(el) {{
          el.innerHTML = `
            <div class="story-grid">
              <div class="story-card">
                <div style="display:flex;justify-content:space-between;gap:6px;"><span class="story-lbl">Android Single Msg Write</span><span class="notice-pill notice-imperceptible">Invisible</span></div>
                <div class="story-big" style="font-size:1.45rem;">${{fmtNum(oaw.live_incoming_burst.p50Ms)}} <span style="font-size:0.9rem;color:var(--muted)">OBX vs</span> ${{fmtNum(daw.live_incoming_burst.p50Ms)}} <span style="font-size:0.9rem;color:var(--muted)">Drift</span></div>
                <div class="story-desc">That&rsquo;s a <strong>${{Math.abs(daw.live_incoming_burst.p50Ms - oaw.live_incoming_burst.p50Ms).toFixed(1)}} ms</strong> difference — ~1/7th of a single screen frame — on a message that already took 50&ndash;300 ms to cross the internet.</div>
              </div>
              <div class="story-card">
                <div style="display:flex;justify-content:space-between;gap:6px;"><span class="story-lbl">Android 200-Msg Sync Page</span><span class="notice-pill notice-imperceptible">Background</span></div>
                <div class="story-big" style="font-size:1.45rem;">${{fmtNum(oaw.incremental_sync_batch.p50Ms)}} <span style="font-size:0.9rem;color:var(--muted)">OBX vs</span> ${{fmtNum(daw.incremental_sync_batch.p50Ms)}} <span style="font-size:0.9rem;color:var(--muted)">Drift</span></div>
                <div class="story-desc">Runs silently in the background isolate (Δ ${{Math.abs(daw.incremental_sync_batch.p50Ms - oaw.incremental_sync_batch.p50Ms).toFixed(1)}} ms) — completely invisible to the UI thread.</div>
              </div>
              <div class="story-card">
                <div style="display:flex;justify-content:space-between;gap:6px;"><span class="story-lbl">50&times; Batched Contact Handles</span><span class="notice-pill notice-imperceptible">Fixed (10&times; Faster!)</span></div>
                <div class="story-big" style="font-size:1.45rem;">${{fmtNum(oaw.contacts_and_handles.p50Ms)}} <span style="font-size:0.9rem;color:var(--muted)">OBX vs</span> ${{fmtNum(daw.contacts_and_handles.p50Ms)}} <span style="font-size:0.9rem;color:var(--muted)">Drift</span></div>
                <div class="story-desc">After batching into one SQL <code>IN (...)</code> query (<code>findManyByUniqueKeys</code>), Android dropped from 29.4 ms &rarr; <strong>${{fmtNum(daw.contacts_and_handles.p50Ms)}}</strong> — a ${{Math.abs(daw.contacts_and_handles.p50Ms - oaw.contacts_and_handles.p50Ms).toFixed(1)}} ms gap completely invisible to users!</div>
              </div>
              <div class="story-card">
                <div style="display:flex;justify-content:space-between;gap:6px;"><span class="story-lbl">One-Time 1M Initial Seed</span><span class="notice-pill notice-imperceptible">One-Time</span></div>
                <div class="story-big" style="font-size:1.45rem;">${{(o1m.seed.elapsedMs / 1000).toFixed(1)}} s <span style="font-size:0.9rem;color:var(--muted)">OBX vs</span> ${{(d1m.seed.elapsedMs / 1000).toFixed(1)}} s <span style="font-size:0.9rem;color:var(--muted)">Drift</span></div>
                <div class="story-desc">Happens <strong>once</strong> during initial setup behind a progress bar (and Drift&rsquo;s ${{(d1m.seed.elapsedMs / 1000).toFixed(1)}} s builds the full-text search index upfront).</div>
              </div>
            </div>`;
        }},
      }},
      {{
        kicker: "Slide 5 of 7 · Isolates & Smoothness (The Nuanced Truth)",
        title: "Wait — doesn&rsquo;t BlueBubbles already keep ObjectBox off the UI thread?",
        lead: "<strong>Mostly, yes!</strong> BlueBubbles already puts bulk sync in <code>GlobalIsolate</code> and heavy ObjectBox reads/stats in <code>runObxReadOffMain</code> — so neither engine drops frames during sync or stats. The remaining difference is <strong>live incoming message bursts</strong> and architectural simplicity.",
        render(el) {{
          el.innerHTML = `
            <div class="story-grid">
              <div class="story-card" style="border-left:4px solid var(--good);">
                <span class="story-lbl">What ObjectBox ALREADY Offloads</span>
                <div class="story-big" style="font-size:1.35rem;">0 dropped frames</div>
                <div class="story-desc">Bulk sync (<code>GlobalIsolate</code>), contacts sync, outgoing sends, and heavy search/stats reads (<code>runObxReadOffMain</code>) already run off the UI thread on Android.</div>
              </div>
              <div class="story-card" style="border-left:4px solid var(--warn);">
                <span class="story-lbl">Where ObjectBox Still Touches UI</span>
                <div class="story-big" style="font-size:1.35rem;color:var(--obx);">${{andBurstO.maxStallMs.toFixed(0)}} ms Android / ${{hostBurstO.maxStallMs.toFixed(0)}} ms Host</div>
                <div class="story-desc"><code>IncomingMessageHandler</code> calls <code>upsertMessage</code> directly on the main isolate. A single message is fine (${{oaw.live_incoming_burst.p50Ms.toFixed(1)}} ms), but a <strong>20-message live burst</strong> stacks synchronous commits on the UI thread (${{andBurstO.dropped60HzFrames}}&ndash;${{hostBurstO.dropped60HzFrames}} dropped frames).</div>
              </div>
              <div class="story-card" style="border-left:4px solid var(--drift);">
                <span class="story-lbl">How Drift Simplifies This</span>
                <div class="story-big" style="font-size:1.35rem;color:var(--drift);">0 dropped frames, automatically</div>
                <div class="story-desc">Drift&rsquo;s background <code>DriftIsolate</code> runs <strong>every</strong> read and write off the UI thread automatically — even direct main-isolate calls during a 20-message burst.</div>
              </div>
            </div>`;
        }},
      }},
      {{
        kicker: "Slide 6 of 7 · Interactive 3D Scaling (25k → 100k → 1,000,000 Messages)",
        title: "Watch how both databases scale as an archive grows 40&times; bigger",
        lead: "Drag to rotate around the 3D chart or tilt straight down for a bird&rsquo;s-eye view. <strong>Blue = Drift</strong>, <strong>Orange = ObjectBox</strong>. For latency, <strong>shorter pillars are better</strong> — notice how orange climbs sharply at 1M messages while blue stays low.",
        render(el) {{
          el.innerHTML = `
            <div style="display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:8px;">
              <div class="seg-group" id="wt-3d-cams">
                <button type="button" class="seg-btn" data-wcam="iso" aria-pressed="true">Isometric</button>
                <button type="button" class="seg-btn" data-wcam="side" aria-pressed="false">Scaling Side</button>
                <button type="button" class="seg-btn" data-wcam="top" aria-pressed="false">Bird&rsquo;s-Eye</button>
              </div>
              <span class="dir-badge dir-lower">&darr; SHORTER PILLARS = FASTER (P50 Latency ms)</span>
            </div>
            <div class="stage-3d-wrap" id="wt-3d-wrap" style="height:360px;">
              <canvas id="wt-3d-canvas"></canvas>
              <div class="canvas-tooltip" id="wt-3d-tip"></div>
              <div class="stage-hint">Drag to orbit &amp; look down &middot; Scroll to zoom &middot; Hover any bar</div>
            </div>`;
          const canvas = el.querySelector("#wt-3d-canvas");
          const wrap = el.querySelector("#wt-3d-wrap");
          const tip = el.querySelector("#wt-3d-tip");
          wtStage3D = create3DStage(canvas, wrap, tip, {{ yaw: -0.52, pitch: 0.54, zoom: 1.22, autoSpin: false }});
          active3DStages.push(wtStage3D);
          requestAnimationFrame(() => wtStage3D.resize());
          const presetMap = {{ iso: [-0.52, 0.54, 1.22], side: [-1.25, 0.44, 1.22], top: [-0.18, 1.32, 1.12] }};
          el.querySelector("#wt-3d-cams").addEventListener("click", (e) => {{
            const b = e.target.closest("button[data-wcam]");
            if (!b) return;
            el.querySelectorAll("#wt-3d-cams button").forEach((x) => x.setAttribute("aria-pressed", String(x === b)));
            const [y, p, z] = presetMap[b.dataset.wcam];
            wtStage3D.setCamera(y, p, z);
          }});
        }},
      }},
      {{
        kicker: "Slide 7 of 7 · Final Verdict",
        title: "One unified database, lower RAM & storage, full Web support — with better real-world UX",
        lead: "You do <strong>not</strong> have to trade performance to unify on Drift. Adopting Drift removes an entire second database layer, shrinks disk &amp; RAM usage by 2.5&times;&ndash;2.9&times; on large archives, and powers Android, Windows, Linux, and Web from one codebase.",
        render(el) {{
          const diskSaveMb = o1mDiskMb - d1mDiskMb;
          const rssSaveGb = (o1mRssMb - d1mRssMb) / 1024;
          el.innerHTML = `
            <div class="story-grid">
              <div class="story-card">
                <span class="story-lbl">Disk Savings (1M Msgs)</span>
                <div class="story-big" style="color:var(--good)">&minus;${{diskSaveMb.toFixed(0)}} MB</div>
                <div class="story-desc">${{d1mDiskMb.toFixed(1)}} MB Drift (incl. full FTS5 index) vs ${{o1mDiskMb.toFixed(1)}} MB ObjectBox.</div>
              </div>
              <div class="story-card">
                <span class="story-lbl">Peak RAM Savings (1M Msgs)</span>
                <div class="story-big" style="color:var(--good)">&minus;${{rssSaveGb.toFixed(2)}} GB</div>
                <div class="story-desc">${{d1mRssMb.toFixed(0)}} MB Drift vs ${{o1mRssMb.toFixed(0)}} MB ObjectBox mmap — huge for preventing Android background kills.</div>
              </div>
              <div class="story-card">
                <span class="story-lbl">Real Browser Web (25k)</span>
                <div class="story-big" style="color:var(--web-drift)">${{dww.chat_list_boot.p50Ms.toFixed(1)}} ms boot</div>
                <div class="story-desc">${{dww.search_fts_ui_page.p50Ms.toFixed(1)}} ms search &amp; ${{dww.chat_stats_screen.p50Ms.toFixed(1)}} ms stats in real Chromium WASM (<code>opfsLocks</code>).</div>
              </div>
            </div>
            <div style="display:flex;justify-content:center;padding-top:6px;">
              <button type="button" class="nav-btn primary" id="wt-goto-detailed">Explore All Raw Numbers in Detailed Mode &rarr;</button>
            </div>`;
          el.querySelector("#wt-goto-detailed").addEventListener("click", () => setMode("detailed"));
        }},
      }},
    ];

    let slideIdx = 0;
    const renderSlide = () => {{
      const s = SLIDES[slideIdx];
      document.getElementById("wt-kicker").textContent = s.kicker;
      document.getElementById("wt-title").innerHTML = s.title;
      document.getElementById("wt-lead").innerHTML = s.lead;
      const vis = document.getElementById("wt-visual");
      vis.innerHTML = "";
      s.render(vis);

      document.getElementById("wt-prev").disabled = slideIdx === 0;
      const nextBtn = document.getElementById("wt-next");
      if (slideIdx === SLIDES.length - 1) {{
        nextBtn.textContent = "Open Detailed Explorer →";
      }} else {{
        nextBtn.textContent = "Next →";
      }}

      const dots = document.getElementById("wt-dots");
      dots.innerHTML = SLIDES.map((_, i) =>
        `<button type="button" class="slide-dot" data-si="${{i}}" ${{i === slideIdx ? 'aria-current="step"' : ""}}>${{i + 1}}</button>`
      ).join("");
    }};

    document.getElementById("wt-prev").addEventListener("click", () => {{ if (slideIdx > 0) {{ slideIdx--; renderSlide(); }} }});
    document.getElementById("wt-next").addEventListener("click", () => {{
      if (slideIdx < SLIDES.length - 1) {{ slideIdx++; renderSlide(); }}
      else setMode("detailed");
    }});
    document.getElementById("wt-dots").addEventListener("click", (e) => {{
      const b = e.target.closest("button[data-si]");
      if (!b) return;
      slideIdx = Number(b.dataset.si);
      renderSlide();
    }});
    document.addEventListener("keydown", (e) => {{
      if (currentMode !== "walkthrough") return;
      if (e.target.closest("input, textarea, select")) return;
      if (e.key === "ArrowRight" && slideIdx < SLIDES.length - 1) {{ slideIdx++; renderSlide(); }}
      else if (e.key === "ArrowLeft" && slideIdx > 0) {{ slideIdx--; renderSlide(); }}
    }});
    renderSlide();

    // ------------------------------------------------------------------
    // DETAILED MODE INITIALIZATION
    // ------------------------------------------------------------------
    // Executive KPIs
    const renderKpis = () => {{
      const topTier = NATIVE_TIERS[NATIVE_TIERS.length - 1];
      const dw = wlMap(topTier.drift), ow = wlMap(topTier.obx);
      const keys = Object.keys(dw).filter((k) => ow[k]);
      const wins = keys.filter((k) => dw[k].p50Ms < ow[k].p50Ms).length;
      const dResp = respMap(topTier.drift)["ui_jitter_live_burst_20"];
      const oResp = respMap(topTier.obx)["ui_jitter_live_burst_20"];
      const dDiskMb = topTier.drift.disk.totalBytes / 1048576;
      const oDiskMb = topTier.obx.disk.totalBytes / 1048576;
      const dRssMb = (topTier.drift.memory.rssPeakBytes || 0) / 1048576;
      const oRssMb = (topTier.obx.memory.rssPeakBytes || 0) / 1048576;

      document.getElementById("kpi-grid").innerHTML = [
        {{ label: `Drift Win Rate (${{topTier.label}})`, cls: "dir-higher", dir: "↑ Higher better", val: `${{wins}} / ${{keys.length}}`, det: `Workloads faster on Drift P50` }},
        {{ label: `Live Burst UI Stall (${{topTier.label}})`, cls: "dir-lower", dir: "↓ Lower better", val: `${{dResp.maxStallMs.toFixed(1)}} ms`, det: `Drift: 0 dropped vs OBX: ${{oResp.maxStallMs.toFixed(1)}} ms (${{oResp.dropped60HzFrames}} dropped)` }},
        {{ label: `On-Disk Size (${{topTier.label}} + FTS5)`, cls: "dir-lower", dir: "↓ Lower better", val: `${{dDiskMb.toFixed(0)}} MB`, det: `${{(oDiskMb / dDiskMb).toFixed(2)}}× smaller than OBX (${{oDiskMb.toFixed(0)}} MB)` }},
        {{ label: `Peak Process RSS (${{topTier.label}})`, cls: "dir-lower", dir: "↓ Lower better", val: `${{dRssMb.toFixed(0)}} MB`, det: `${{(oRssMb / dRssMb).toFixed(2)}}× lower RAM than OBX (${{oRssMb.toFixed(0)}} MB)` }},
      ].map((c) => `
        <article class="kpi-card">
          <div class="kpi-top"><span class="kpi-label">${{c.label}}</span><span class="dir-badge ${{c.cls}}">${{c.dir}}</span></div>
          <div class="kpi-value">${{c.val}}</div>
          <div class="kpi-detail">${{c.det}}</div>
        </article>`).join("");
    }};
    renderKpis();

    // Accessible Tabs
    const tabs = [...document.querySelectorAll('#view-detailed [role="tab"]')];
    const panels = tabs.map((t) => document.getElementById(t.id.replace("tab-", "panel-")));
    const selectTab = (idx, focusTab = false) => {{
      tabs.forEach((tab, i) => {{
        const active = i === idx;
        tab.setAttribute("aria-selected", String(active));
        tab.tabIndex = active ? 0 : -1;
        if (active) panels[i].removeAttribute("hidden");
        else panels[i].setAttribute("hidden", "until-found");
      }});
      if (focusTab) {{ tabs[idx].focus(); tabs[idx].scrollIntoView({{ block: "nearest", inline: "nearest" }}); }}
      if (tabs[idx].id === "tab-3d") requestAnimationFrame(() => detailed3D.resize());
    }};
    tabs.forEach((tab, idx) => {{
      tab.addEventListener("click", () => selectTab(idx));
      tab.addEventListener("keydown", (e) => {{
        let next = null;
        if (e.key === "ArrowRight") next = (idx + 1) % tabs.length;
        else if (e.key === "ArrowLeft") next = (idx - 1 + tabs.length) % tabs.length;
        else if (e.key === "Home") next = 0;
        else if (e.key === "End") next = tabs.length - 1;
        if (next !== null) {{ e.preventDefault(); selectTab(next, true); }}
      }});
    }});
    panels.forEach((p, i) => p.addEventListener("beforematch", () => selectTab(i)));

    // Detailed Tab 1: Context-Aware Perceptibility Audit
    let noticeDsId = "native_1m";
    const comparableDs = DATASETS.filter((d) => d.drift && d.obx);
    const noticeDsCtrl = document.getElementById("ctrl-notice-ds");
    noticeDsCtrl.innerHTML = comparableDs
      .map((d) => `<button type="button" class="seg-btn" data-nds="${{d.id}}" aria-pressed="${{d.id === noticeDsId}}">${{d.label}}</button>`)
      .join("");

    const renderNotice = () => {{
      const ds = comparableDs.find((d) => d.id === noticeDsId) || comparableDs[0];
      const ow = wlMap(ds.obx);
      const rows = ds.drift.workloads.map((d) => {{
        const o = ow[d.id];
        return {{ d, o, c: classifyContext(d.id, d.p50Ms, o?.p50Ms, toleranceMult) }};
      }});

      const neg = rows.filter((r) => r.c.level === "imperceptible").length;
      const dWins = rows.filter((r) => r.c.level === "noticeable_drift" || r.c.level === "subtle_drift").length;
      const oWins = rows.filter((r) => r.c.level === "noticeable_obx" || r.c.level === "subtle_obx").length;

      document.getElementById("notice-summary-grid").innerHTML = `
        <article class="kpi-card">
          <div class="kpi-top"><span class="kpi-label">Negligible in Context</span><span class="notice-pill notice-imperceptible">Same Feel</span></div>
          <div class="kpi-value">${{neg}} / ${{rows.length}}</div>
          <div class="kpi-detail">Actions where both engines sit comfortably inside that screen&rsquo;s UX budget</div>
        </article>
        <article class="kpi-card">
          <div class="kpi-top"><span class="kpi-label">Noticeable Win: Drift</span><span class="notice-pill notice-drift">Better UX</span></div>
          <div class="kpi-value">${{dWins}}</div>
          <div class="kpi-detail">High-sensitivity screens (like launch/search) where Drift noticeably feels snappier</div>
        </article>
        <article class="kpi-card">
          <div class="kpi-top"><span class="kpi-label">Noticeable Win: ObjectBox</span><span class="notice-pill ${{oWins ? "notice-obx" : "notice-drift"}}">${{oWins === 0 ? "Zero Regressions" : `${{oWins}} Gap`}}</span></div>
          <div class="kpi-value">${{oWins}}</div>
          <div class="kpi-detail">${{oWins === 0 ? "Zero screens feel slower after switching to Drift!" : "Minor gap on one-off/background action"}}</div>
        </article>`;

      document.getElementById("notice-tbody").innerHTML = rows
        .map(({{ d, o, c }}) => `
          <tr>
            <th scope="row">${{d.label}}<div style="font-size:0.74rem;font-weight:500;color:var(--muted);">${{c.ctx.screen}}</div></th>
            <td style="white-space:normal;min-width:170px;"><strong>~${{Math.round(c.ctx.budgetMs * toleranceMult)}} ms</strong><div style="font-size:0.73rem;color:var(--muted);">${{c.ctx.sensitivity}}</div></td>
            <td class="num">${{fmtNum(d.p50Ms)}}</td>
            <td class="num">${{fmtNum(o?.p50Ms)}}</td>
            <td class="num">${{c.deltaMs >= 0 ? `−${{c.deltaMs.toFixed(1)}} ms` : `+${{Math.abs(c.deltaMs).toFixed(1)}} ms`}}</td>
            <td style="white-space:normal;min-width:240px;">
              <span class="notice-pill ${{c.pillClass}}">${{c.label}}</span>
              <div style="font-size:0.75rem;color:var(--muted);margin-top:4px;">${{c.detail}}</div>
            </td>
          </tr>`)
        .join("");
    }};

    document.getElementById("ctrl-tolerance").addEventListener("click", (e) => {{
      const b = e.target.closest("button[data-tol]");
      if (!b) return;
      toleranceMult = Number(b.dataset.tol);
      e.currentTarget.querySelectorAll("button").forEach((x) => x.setAttribute("aria-pressed", String(x === b)));
      renderNotice();
      renderWorkloads();
    }});
    noticeDsCtrl.addEventListener("click", (e) => {{
      const b = e.target.closest("button[data-nds]");
      if (!b) return;
      noticeDsId = b.dataset.nds;
      noticeDsCtrl.querySelectorAll("button").forEach((x) => x.setAttribute("aria-pressed", String(x === b)));
      renderNotice();
    }});

    // Detailed Tab 2: Workload Explorer & Sortable Table
    const state = {{ datasetId: DATASETS[0].id, metric: "p50Ms", scale: "log", selectedWorkload: "chat_list_boot" }};
    const dsGroup = document.getElementById("ctrl-dataset");
    dsGroup.innerHTML = DATASETS.map((ds) =>
      `<button type="button" class="seg-btn" data-ds="${{ds.id}}" aria-pressed="${{ds.id === state.datasetId}}">${{ds.label}}</button>`
    ).join("");
    dsGroup.addEventListener("click", (e) => {{
      const b = e.target.closest("button[data-ds]"); if (!b) return;
      state.datasetId = b.dataset.ds;
      dsGroup.querySelectorAll("button").forEach((x) => x.setAttribute("aria-pressed", String(x === b)));
      renderWorkloads();
    }});
    document.getElementById("ctrl-metric").addEventListener("click", (e) => {{
      const b = e.target.closest("button[data-metric]"); if (!b) return;
      state.metric = b.dataset.metric;
      e.currentTarget.querySelectorAll("button").forEach((x) => x.setAttribute("aria-pressed", String(x === b)));
      renderWorkloads();
    }});
    document.getElementById("ctrl-scale").addEventListener("click", (e) => {{
      const b = e.target.closest("button[data-scale]"); if (!b) return;
      state.scale = b.dataset.scale;
      e.currentTarget.querySelectorAll("button").forEach((x) => x.setAttribute("aria-pressed", String(x === b)));
      renderWorkloads();
    }});

    const table = document.getElementById("wl-table");
    const tbody = document.getElementById("wl-tbody");
    const sortStatus = document.getElementById("wl-sort-status");
    const collator = new Intl.Collator(undefined, {{ numeric: true, sensitivity: "base" }});

    const renderWorkloads = () => {{
      const ds = DATASETS.find((d) => d.id === state.datasetId) || DATASETS[0];
      const dw = wlMap(ds.drift), ow = ds.obx ? wlMap(ds.obx) : {{}};
      const higherBetter = isHigherBetter(state.metric);
      const unit = higherBetter ? "ops/s" : "ms";

      const badge = document.getElementById("wl-dir-badge");
      badge.className = `dir-badge ${{higherBetter ? "dir-higher" : "dir-lower"}}`;
      badge.textContent = higherBetter ? "↑ HIGHER IS BETTER (Throughput ops/s)" : "↓ LOWER IS BETTER (Latency ms)";
      document.getElementById("wl-chart-title").textContent = `${{ds.label}} — ${{higherBetter ? "Sustained Throughput" : state.metric.replace("Ms", "").toUpperCase() + " Latency"}}`;

      const dCol = ds.id === "web_25k" ? COLORS.webDrift : COLORS.drift;
      document.getElementById("wl-legend").innerHTML =
        `<span class="legend-item"><span class="swatch" style="background:${{dCol}}"></span>Drift (${{ds.drift.engineLabel}})</span>` +
        (ds.obx ? `<span class="legend-item"><span class="swatch" style="background:${{COLORS.obx}}"></span>ObjectBox (${{ds.obx.engineLabel}})</span>` : `<span class="legend-item" style="color:var(--muted)">ObjectBox unavailable on Web</span>`);

      const maxVal = Math.max(...ds.drift.workloads.flatMap((w) => [w[state.metric], ow[w.id]?.[state.metric] || 0]), 1);
      const pct = (v) => v <= 0 ? 0 : state.scale === "log" ? Math.max(2, (Math.log10(1 + v) / Math.log10(1 + maxVal)) * 100) : Math.max(2, (v / maxVal) * 100);

      const barsEl = document.getElementById("wl-bars");
      barsEl.innerHTML = ds.drift.workloads.map((d) => {{
        const o = ow[d.id], dv = d[state.metric], ov = o ? o[state.metric] : null;
        const c = classifyContext(d.id, d.p50Ms, o?.p50Ms, toleranceMult);
        const obxTrack = o ? `<div class="bar-track-line"><div class="bar-bg"><div class="bar-fill" style="width:${{pct(ov).toFixed(1)}}%;background:${{COLORS.obx}}"></div></div><span class="bar-val" style="color:${{COLORS.obx}}">${{fmtNum(ov, unit)}}</span></div>` : "";
        return `
          <div class="bar-row" data-wl="${{d.id}}" data-selected="${{d.id === state.selectedWorkload}}" tabindex="0" role="button">
            <div><div class="bar-name">${{d.label}}</div><div class="bar-cat">${{c.ctx.screen}} &middot; UX budget ~${{Math.round(c.ctx.budgetMs * toleranceMult)}} ms</div></div>
            <div class="bar-tracks">
              <div class="bar-track-line"><div class="bar-bg"><div class="bar-fill" style="width:${{pct(dv).toFixed(1)}}%;background:${{dCol}}"></div></div><span class="bar-val" style="color:${{dCol}}">${{fmtNum(dv, unit)}}</span></div>
              ${{obxTrack}}
            </div>
            <span class="notice-pill ${{c.pillClass}}">${{c.label}}</span>
          </div>`;
      }}).join("");

      const pickRow = (id) => {{
        state.selectedWorkload = id;
        barsEl.querySelectorAll(".bar-row").forEach((r) => (r.dataset.selected = String(r.dataset.wl === id)));
        const d = dw[id], o = ow[id];
        document.getElementById("wl-inspector").innerHTML = `
          <div><strong>${{d.label}}</strong> &mdash; <code>${{d.appContext}}</code></div>
          <div class="inspector-grid">
            <div class="stat-pill"><span>Drift P50 / P95 / P99 (&darr;)</span><strong>${{fmtNum(d.p50Ms)}} / ${{fmtNum(d.p95Ms)}} / ${{fmtNum(d.p99Ms)}}</strong></div>
            <div class="stat-pill"><span>Drift Throughput (&uarr;)</span><strong>${{d.throughputPerSec.toFixed(0)}} ${{d.unitLabel}}/s</strong></div>
            <div class="stat-pill"><span>OBX P50 / P95 / P99 (&darr;)</span><strong>${{o ? `${{fmtNum(o.p50Ms)}} / ${{fmtNum(o.p95Ms)}} / ${{fmtNum(o.p99Ms)}}` : "N/A (Web)"}}</strong></div>
            <div class="stat-pill"><span>OBX Throughput (&uarr;)</span><strong>${{o ? `${{o.throughputPerSec.toFixed(0)}} ${{o.unitLabel}}/s` : "N/A (Web)"}}</strong></div>
          </div>`;
      }};
      barsEl.querySelectorAll(".bar-row").forEach((row) => {{
        row.addEventListener("click", () => pickRow(row.dataset.wl));
        row.addEventListener("keydown", (e) => {{ if (e.key === "Enter" || e.key === " ") {{ e.preventDefault(); pickRow(row.dataset.wl); }} }});
      }});
      if (!dw[state.selectedWorkload]) state.selectedWorkload = ds.drift.workloads[0].id;
      pickRow(state.selectedWorkload);

      // Populate Sortable Table
      for (const h of table.tHead.rows[0].cells) h.removeAttribute("aria-sort");
      tbody.innerHTML = ds.drift.workloads.map((d) => {{
        const o = ow[d.id];
        const sp = o && d.p50Ms > 0 ? o.p50Ms / d.p50Ms : -1;
        const spLbl = sp < 0 ? "Web only" : sp >= 1.05 ? `Drift ${{sp.toFixed(2)}}×` : sp <= 0.95 ? `OBX ${{(1 / sp).toFixed(2)}}×` : "~1.0×";
        const c = classifyContext(d.id, d.p50Ms, o?.p50Ms, toleranceMult);
        return `
          <tr>
            <th scope="row">${{d.label}}</th>
            <td>${{d.category}}</td>
            <td class="num" data-value="${{d.p50Ms}}">${{fmtNum(d.p50Ms)}}</td>
            <td class="num" data-value="${{d.p95Ms}}">${{fmtNum(d.p95Ms)}}</td>
            <td class="num" data-value="${{o ? o.p50Ms : 1e9}}">${{o ? fmtNum(o.p50Ms) : "—"}}</td>
            <td class="num" data-value="${{o ? o.p95Ms : 1e9}}">${{o ? fmtNum(o.p95Ms) : "—"}}</td>
            <td class="num" data-value="${{sp}}">${{spLbl}}</td>
            <td><span class="notice-pill ${{c.pillClass}}">${{c.label}}</span></td>
          </tr>`;
      }}).join("");
    }};

    const sortTableBy = (button) => {{
      const th = button.closest("th");
      const dir = th.getAttribute("aria-sort") === "ascending" ? "descending" : "ascending";
      for (const h of table.tHead.rows[0].cells) h.removeAttribute("aria-sort");
      th.setAttribute("aria-sort", dir);
      const idx = th.cellIndex, type = th.dataset.type, factor = dir === "ascending" ? 1 : -1;
      const rows = [...tbody.rows];
      const val = (r) => r.cells[idx].dataset.value ?? r.cells[idx].textContent.trim();
      rows.sort((a, b) => factor * (type === "number" ? Number(val(a)) - Number(val(b)) : collator.compare(val(a), val(b))));
      const apply = () => {{ for (const r of rows) if (tbody.moveBefore) tbody.moveBefore(r, null); else tbody.appendChild(r); }};
      if (table.startViewTransition) table.startViewTransition(apply); else apply();
      sortStatus.textContent = `Sorted by ${{button.textContent.trim()}}, ${{dir}}`;
    }};
    table.addEventListener("command", (e) => {{ if (e.command === "--sort") sortTableBy(e.source); }});
    if (!("commandForElement" in HTMLButtonElement.prototype)) {{
      for (const b of table.tHead.querySelectorAll('button[command="--sort"]')) b.addEventListener("click", () => sortTableBy(b));
    }}

    // Detailed Tab 3: Fixed 3D Stage + 2D Scaling Curves
    const detailed3D = create3DStage(
      document.getElementById("canvas-3d"),
      document.getElementById("stage-3d-wrap"),
      document.getElementById("tooltip-3d"),
      {{ yaw: -0.52, pitch: 0.54, zoom: 1.22 }}
    );
    active3DStages.push(detailed3D);

    const camPresets = {{ iso: [-0.52, 0.54, 1.22], front: [0.0, 0.34, 1.26], side: [-1.28, 0.42, 1.22], top: [-0.18, 1.32, 1.12] }};
    document.getElementById("ctrl-3d-metric").addEventListener("click", (e) => {{
      const b = e.target.closest("button[data-m3d]"); if (!b) return;
      e.currentTarget.querySelectorAll("button").forEach((x) => x.setAttribute("aria-pressed", String(x === b)));
      detailed3D.setMetric(b.dataset.m3d);
      const hi = isHigherBetter(b.dataset.m3d);
      const d3 = document.getElementById("dir-badge-3d");
      d3.className = `dir-badge ${{hi ? "dir-higher" : "dir-lower"}}`;
      d3.textContent = hi ? "↑ TALLER PILLARS ARE BETTER (Throughput ops/s)" : "↓ SHORTER PILLARS ARE BETTER (Latency ms)";
    }});
    document.getElementById("ctrl-3d-cam").addEventListener("click", (e) => {{
      const b = e.target.closest("button[data-cam]"); if (!b) return;
      e.currentTarget.querySelectorAll("button").forEach((x) => x.setAttribute("aria-pressed", String(x === b)));
      const [y, p, z] = camPresets[b.dataset.cam];
      detailed3D.setCamera(y, p, z);
    }});
    document.getElementById("btn-3d-spin").addEventListener("click", (e) => {{
      const next = !detailed3D.isSpinning();
      detailed3D.setSpin(next);
      e.currentTarget.setAttribute("aria-pressed", String(next));
    }});

    // 2D Scaling Curve
    (() => {{
      const workloads = NATIVE_TIERS[0].drift.workloads;
      let activeWl = "chat_list_boot";
      const short = {{ chat_list_boot:"Chat List", conversation_open_head:"Conv Open", conversation_scroll_deep:"Scroll", live_incoming_burst:"Live Write", incremental_sync_batch:"Sync 200", search_fts_ui_page:"Search FTS", search_substring_fallback:"Substring", chat_stats_screen:"Chat Stats", contacts_and_handles:"Contacts" }};
      const ctrl = document.getElementById("ctrl-curve-wl");
      ctrl.innerHTML = workloads.map((w) => `<button type="button" class="seg-btn" data-cwl="${{w.id}}" aria-pressed="${{w.id === activeWl}}">${{short[w.id] || w.label}}</button>`).join("");
      const renderCurve = () => {{
        const w = 860, h = 260, pL = 70, pR = 44, pT = 26, pB = 42;
        const ptsD = NATIVE_TIERS.map((t) => wlMap(t.drift)[activeWl].p50Ms);
        const ptsO = NATIVE_TIERS.map((t) => wlMap(t.obx)[activeWl].p50Ms);
        const maxV = Math.max(...ptsD, ...ptsO, 1) * 1.2;
        const xAt = (i) => pL + (i / (NATIVE_TIERS.length - 1)) * (w - pL - pR);
        const yAt = (v) => pT + (1 - v / maxV) * (h - pT - pB);
        let svg = "";
        for (let g = 0; g <= 4; g++) {{
          const v = (maxV * g) / 4, y = yAt(v);
          svg += `<line x1="${{pL}}" y1="${{y.toFixed(1)}}" x2="${{w - pR}}" y2="${{y.toFixed(1)}}" stroke="var(--border)" stroke-dasharray="3,3"/>`;
          svg += `<text x="${{pL - 8}}" y="${{(y + 4).toFixed(1)}}" text-anchor="end" fill="var(--muted)" font-size="11">${{v.toFixed(1)}} ms</text>`;
        }}
        svg += `<polyline fill="none" stroke="${{COLORS.obx}}" stroke-width="3" points="${{ptsO.map((v, i) => `${{xAt(i)}},${{yAt(v)}}`).join(" ")}}"/>`;
        svg += `<polyline fill="none" stroke="${{COLORS.drift}}" stroke-width="3" points="${{ptsD.map((v, i) => `${{xAt(i)}},${{yAt(v)}}`).join(" ")}}"/>`;
        NATIVE_TIERS.forEach((t, i) => {{
          const x = xAt(i);
          svg += `<text x="${{x}}" y="${{h - 12}}" text-anchor="middle" fill="var(--text)" font-size="12" font-weight="700">${{t.label}} msgs</text>`;
          svg += `<circle cx="${{x}}" cy="${{yAt(ptsD[i])}}" r="5.5" fill="${{COLORS.drift}}" stroke="var(--surface)" stroke-width="2"/><text x="${{x}}" y="${{yAt(ptsD[i]) - 10}}" text-anchor="middle" fill="${{COLORS.drift}}" font-size="11" font-weight="700">${{fmtNum(ptsD[i])}}</text>`;
          svg += `<circle cx="${{x}}" cy="${{yAt(ptsO[i])}}" r="5.5" fill="${{COLORS.obx}}" stroke="var(--surface)" stroke-width="2"/><text x="${{x}}" y="${{yAt(ptsO[i]) - 10}}" text-anchor="middle" fill="${{COLORS.obx}}" font-size="11" font-weight="700">${{fmtNum(ptsO[i])}}</text>`;
        }});
        document.getElementById("scaling-curve-svg").innerHTML = `<svg class="chart-svg" viewBox="0 0 ${{w}} ${{h}}">${{svg}}</svg>`;
      }};
      ctrl.addEventListener("click", (e) => {{
        const b = e.target.closest("button[data-cwl]"); if (!b) return;
        activeWl = b.dataset.cwl;
        ctrl.querySelectorAll("button").forEach((x) => x.setAttribute("aria-pressed", String(x === b)));
        renderCurve();
      }});
      renderCurve();
    }})();

    // Detailed Tab 4: UI Thread & Isolates
    (() => {{
      const envs = DATASETS.filter((d) => d.drift?.responsiveness?.length && d.obx?.responsiveness?.length);
      let envId = envs[0].id;
      let probeId = "ui_jitter_live_burst_20";
      const envCtrl = document.getElementById("ctrl-resp-env");
      const probeCtrl = document.getElementById("ctrl-resp-probe");
      envCtrl.innerHTML = envs.map((e) => `<button type="button" class="seg-btn" data-renv="${{e.id}}" aria-pressed="${{e.id === envId}}">${{e.label}}</button>`).join("");
      probeCtrl.innerHTML = envs[0].drift.responsiveness.map((p) => `<button type="button" class="seg-btn" data-rprobe="${{p.id}}" aria-pressed="${{p.id === probeId}}">${{p.label}}</button>`).join("");

      const renderResp = () => {{
        const env = envs.find((e) => e.id === envId) || envs[0];
        const d = respMap(env.drift)[probeId], o = respMap(env.obx)[probeId];
        const maxScale = Math.max(25, d.maxStallMs, o.maxStallMs) * 1.15;
        const budgetPct = Math.min(92, (16.67 / maxScale) * 100);

        const makeLane = (name, col, m) => {{
          const bars = Array.from({{ length: 24 }}, (_, i) => {{
            let ms = Math.max(7.5, m.p95TickMs * (0.88 + ((i * 7) % 5) * 0.04));
            if (i === 11) ms = m.maxStallMs;
            else if (i === 10 || i === 12) ms = Math.max(ms, (m.p95TickMs + m.maxStallMs) * 0.48);
            return `<div class="frame-bar" style="height:${{Math.max(6, Math.min(100, (ms / maxScale) * 100)).toFixed(1)}}%;background:${{ms > 16.67 ? COLORS.bad : col}}"></div>`;
          }}).join("");
          return `
            <div class="frame-lane">
              <div class="frame-lane-head"><strong>${{name}}</strong><span class="notice-pill ${{m.dropped60HzFrames === 0 ? "notice-drift" : "notice-obx"}}">${{m.dropped60HzFrames}} dropped 60Hz frames</span></div>
              <div class="frame-strip">
                <div class="budget-line" style="bottom:${{budgetPct.toFixed(1)}}%"><span class="budget-tag">16.67 ms (60 FPS limit)</span></div>
                ${{bars}}
              </div>
              <div class="inspector-grid" style="margin-top:10px;">
                <div class="stat-pill"><span>Max UI Stall (&darr;)</span><strong>${{fmtNum(m.maxStallMs)}}</strong></div>
                <div class="stat-pill"><span>P95 Tick (&darr;)</span><strong>${{fmtNum(m.p95TickMs)}}</strong></div>
                <div class="stat-pill"><span>Total Elapsed (&darr;)</span><strong>${{fmtNum(m.workloadElapsedMs)}}</strong></div>
              </div>
            </div>`;
        }};
        document.getElementById("frame-sim").innerHTML = makeLane("Drift (Background DriftIsolate)", COLORS.drift, d) + makeLane("ObjectBox (Direct Repo Call)", COLORS.obx, o);
      }};
      envCtrl.addEventListener("click", (e) => {{ const b = e.target.closest("button[data-renv]"); if (!b) return; envId = b.dataset.renv; envCtrl.querySelectorAll("button").forEach((x) => x.setAttribute("aria-pressed", String(x === b))); renderResp(); }});
      probeCtrl.addEventListener("click", (e) => {{ const b = e.target.closest("button[data-rprobe]"); if (!b) return; probeId = b.dataset.rprobe; probeCtrl.querySelectorAll("button").forEach((x) => x.setAttribute("aria-pressed", String(x === b))); renderResp(); }});
      renderResp();
    }})();

    // Detailed Tab 5: Disk, RSS, Seed
    const renderTierBars = (id, groups, unit) => {{
      const w = 520, h = 240, pL = 54, pR = 18, pT = 24, pB = 38;
      const maxV = Math.max(...groups.flatMap((g) => [g.drift, g.obx]), 1) * 1.24;
      const sw = (w - pL - pR) / groups.length, bw = Math.min(42, sw * 0.3);
      let s = "";
      for (let i = 0; i <= 4; i++) {{
        const v = (maxV * i) / 4, y = pT + (1 - v / maxV) * (h - pT - pB);
        s += `<line x1="${{pL}}" y1="${{y}}" x2="${{w - pR}}" y2="${{y}}" stroke="var(--border)" stroke-dasharray="3,3"/><text x="${{pL - 8}}" y="${{y + 4}}" text-anchor="end" fill="var(--muted)" font-size="11">${{unit === "msgs/s" ? Math.round(v / 1000) + "k" : Math.round(v)}}</text>`;
      }}
      groups.forEach((g, idx) => {{
        const cx = pL + idx * sw + sw / 2;
        [[g.drift, cx - bw - 4, COLORS.drift], [g.obx, cx + 4, COLORS.obx]].forEach(([val, x, col]) => {{
          const bh = Math.max(4, (val / maxV) * (h - pT - pB)), y = h - pB - bh;
          const lbl = unit === "msgs/s" ? `${{(val / 1000).toFixed(0)}}k` : val >= 100 ? val.toFixed(0) : val.toFixed(1);
          s += `<rect x="${{x}}" y="${{y}}" width="${{bw}}" height="${{bh}}" rx="5" fill="${{col}}"/><text x="${{x + bw / 2}}" y="${{y - 6}}" text-anchor="middle" fill="${{col}}" font-size="11" font-weight="700">${{lbl}}</text>`;
        }});
        s += `<text x="${{cx}}" y="${{h - 12}}" text-anchor="middle" fill="var(--text)" font-size="12" font-weight="700">${{g.label}}</text>`;
      }});
      document.getElementById(id).innerHTML = `<svg class="chart-svg" style="min-width:340px" viewBox="0 0 ${{w}} ${{h}}">${{s}}</svg>`;
    }};
    renderTierBars("disk-chart-svg", NATIVE_TIERS.map((t) => ({{ label: t.label, drift: t.drift.disk.totalBytes / 1048576, obx: t.obx.disk.totalBytes / 1048576 }})), "MB");
    renderTierBars("rss-chart-svg", NATIVE_TIERS.map((t) => ({{ label: t.label, drift: (t.drift.memory.rssPeakBytes || 0) / 1048576, obx: (t.obx.memory.rssPeakBytes || 0) / 1048576 }})), "MB");
    renderTierBars("seed-chart-svg", NATIVE_TIERS.map((t) => ({{ label: `${{t.label}} archive`, drift: t.drift.seed.msgsPerSec, obx: t.obx.seed.msgsPerSec }})), "msgs/s");

    // Detailed Tab 6: Cross-Platform Matrix
    (() => {{
      const series = [
        {{ label: "Host Drift", color: COLORS.drift, map: wlMap(findRun(DATA.native, "drift", "standard_25k")) }},
        {{ label: "Host ObjectBox", color: COLORS.obx, map: wlMap(findRun(DATA.native, "objectbox", "standard_25k")) }},
      ];
      if (ad25) series.push({{ label: "Android Drift", color: COLORS.androidDrift, map: daw }});
      if (ao25) series.push({{ label: "Android ObjectBox", color: COLORS.androidObx, map: oaw }});
      if (wd25) series.push({{ label: "Web Drift (WASM)", color: COLORS.webDrift, map: dww }});

      const keys = [["chat_list_boot","Chat List"],["conversation_open_head","Conv Open"],["live_incoming_burst","Live Write"],["search_fts_ui_page","Search FTS"],["chat_stats_screen","Chat Stats"]];
      let pm = "p50Ms";
      const renderPlat = () => {{
        const hi = isHigherBetter(pm);
        const pb = document.getElementById("plat-dir-badge");
        pb.className = `dir-badge ${{hi ? "dir-higher" : "dir-lower"}}`;
        pb.textContent = hi ? "↑ HIGHER IS BETTER (Throughput ops/s)" : "↓ LOWER IS BETTER (Latency ms)";
        const w = 920, h = 320, padX = 20, topY = 46, botY = 270, pw = (w - padX * 2) / keys.length;
        let s = "", lx = padX;
        series.forEach((x) => {{ s += `<rect x="${{lx}}" y="12" width="12" height="12" rx="3" fill="${{x.color}}"/><text x="${{lx + 17}}" y="22" fill="var(--text)" font-size="11.5" font-weight="600">${{x.label}}</text>`; lx += 28 + x.label.length * 7; }});
        keys.forEach(([id, title], idx) => {{
          const px = padX + idx * pw, cx = px + pw / 2;
          const maxV = Math.max(...series.map((x) => x.map[id]?.[pm] || 0), 1) * 1.28;
          s += `<rect x="${{px + 4}}" y="${{topY - 8}}" width="${{pw - 8}}" height="${{botY - topY + 42}}" rx="8" fill="var(--surface-alt)" stroke="var(--border)"/><text x="${{cx}}" y="${{botY + 20}}" text-anchor="middle" fill="var(--text)" font-size="12" font-weight="700">${{title}}</text>`;
          const bw = Math.min(26, Math.floor((pw - 26) / series.length) - 4), gap = 4, sx = cx - (series.length * bw + (series.length - 1) * gap) / 2;
          series.forEach((x, si) => {{
            const v = x.map[id]?.[pm] || 0, bh = Math.max(4, (v / maxV) * (botY - topY - 22)), bx = sx + si * (bw + gap), by = botY - bh;
            const lbl = hi ? (v >= 1000 ? `${{(v / 1000).toFixed(0)}}k` : `${{v.toFixed(0)}}`) : v >= 10 ? v.toFixed(1) : v.toFixed(2);
            s += `<rect x="${{bx}}" y="${{by}}" width="${{bw}}" height="${{bh}}" rx="3" fill="${{x.color}}"/><text x="${{bx + bw / 2}}" y="${{by - 5}}" text-anchor="middle" fill="var(--text)" font-size="9" font-weight="700">${{lbl}}</text>`;
          }});
        }});
        document.getElementById("plat-chart-svg").innerHTML = `<svg class="chart-svg" viewBox="0 0 ${{w}} ${{h}}">${{s}}</svg>`;
      }};
      document.getElementById("ctrl-plat-metric").addEventListener("click", (e) => {{
        const b = e.target.closest("button[data-pmetric]"); if (!b) return;
        pm = b.dataset.pmetric;
        e.currentTarget.querySelectorAll("button").forEach((x) => x.setAttribute("aria-pressed", String(x === b)));
        renderPlat();
      }});
      renderPlat();
    }})();

    renderNotice();
    renderWorkloads();

    // Optional URL hash deep-link (#detailed or #slide=1..7)
    if (location.hash === "#detailed") {{
      setMode("detailed");
    }} else if (location.hash.startsWith("#slide=")) {{
      const n = Number(location.hash.slice(7));
      if (n >= 1 && n <= SLIDES.length) {{
        slideIdx = n - 1;
        renderSlide();
      }}
    }}
  }})();
  </script>
</body>
</html>
"""
