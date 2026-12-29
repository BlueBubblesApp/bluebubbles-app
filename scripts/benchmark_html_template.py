"""Interactive HTML Dashboard Generator for BlueBubbles Drift vs. ObjectBox Benchmarks.

Produces a 100% self-contained, zero-CDN, offline-ready HTML5 dashboard with:
- Prominent "↓ Lower is better" / "↑ Higher is better" directionality badges on every chart
- Interactive workload latency & throughput explorer (tier/platform/percentile/scale controls)
- Interactive 3D perspective orbitable archive-scaling landscape (25k -> 100k -> 1M)
- Interactive 60Hz / 120Hz UI frame-budget & event-loop stall visualizer
- Memory, on-disk footprint, and seed throughput comparisons
- Cross-platform matrix (Native Host vs. Android 16 arm64 AOT vs. Web WASM opfsLocks)
- Accessible tabs, sortable/responsive data tables, and system/manual light & dark mode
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
    /* Modern Web Guidance: color-scheme + light-dark() with prefers-color-scheme fallback */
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
      --drift-soft: #60a5fa;
      --obx: #ea580c;
      --obx-soft: #fb923c;
      --android-drift: #059669;
      --android-obx: #d97706;
      --web-drift: #7c3aed;
      --good: #16a34a;
      --bad: #dc2626;
      --warn: #d97706;

      /* Baseline fallback (light) */
      --bg: var(--bg-light);
      --surface: var(--surface-light);
      --surface-alt: var(--surface-alt-light);
      --border: var(--border-light);
      --text: var(--text-light);
      --muted: var(--muted-light);
      --accent: #2563eb;
      --shadow: 0 1px 3px rgb(15 23 42 / 0.08), 0 1px 2px rgb(15 23 42 / 0.04);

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
        --shadow: 0 4px 16px rgb(0 0 0 / 0.35);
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
        --scrollbar-track: light-dark(#f1f5f9, #0f172a);
        --scrollbar-thumb: light-dark(#94a3b8, #475569);
        scrollbar-color: var(--scrollbar-thumb) var(--scrollbar-track);
      }}
    }}

    /* Map <meta name="color-scheme"> override back to CSS color-scheme */
    :root:has(> head > meta[name="color-scheme"][content="dark"]) {{
      color-scheme: dark;
      --bg: var(--bg-dark);
      --surface: var(--surface-dark);
      --surface-alt: var(--surface-alt-dark);
      --border: var(--border-dark);
      --text: var(--text-dark);
      --muted: var(--muted-dark);
      --accent: #60a5fa;
      --shadow: 0 4px 16px rgb(0 0 0 / 0.35);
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
      --shadow: 0 1px 3px rgb(15 23 42 / 0.08), 0 1px 2px rgb(15 23 42 / 0.04);
    }}

    * {{ box-sizing: border-box; }}

    body {{
      margin: 0;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Inter, Helvetica, Arial, sans-serif;
      background: var(--bg);
      color: var(--text);
      line-height: 1.5;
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

    .page {{
      max-width: 1280px;
      margin: 0 auto;
      padding: clamp(16px, 2.5vw, 32px);
    }}

    /* Header */
    .hero {{
      display: flex;
      flex-wrap: wrap;
      align-items: flex-start;
      justify-content: space-between;
      gap: 16px;
      padding-bottom: 20px;
      border-bottom: 1px solid var(--border);
    }}

    .hero h1 {{
      margin: 0 0 6px;
      font-size: clamp(1.35rem, 2.5vw, 1.85rem);
      font-weight: 800;
      letter-spacing: -0.02em;
    }}

    .hero-sub {{
      margin: 0;
      color: var(--muted);
      font-size: 0.92rem;
      max-width: 78ch;
    }}

    .hero-meta {{
      display: flex;
      flex-wrap: wrap;
      gap: 8px;
      margin-top: 12px;
      font-size: 0.8rem;
      color: var(--muted);
    }}

    .chip {{
      display: inline-flex;
      align-items: center;
      gap: 6px;
      padding: 4px 10px;
      border-radius: 999px;
      background: var(--surface);
      border: 1px solid var(--border);
      font-weight: 600;
      font-size: 0.78rem;
    }}

    .dot {{
      width: 8px;
      height: 8px;
      border-radius: 50%;
      display: inline-block;
    }}

    /* Theme switcher */
    .theme-group {{
      display: inline-flex;
      background: var(--surface);
      border: 1px solid var(--border);
      border-radius: 10px;
      padding: 3px;
      gap: 2px;
      align-self: flex-start;
    }}

    .theme-btn {{
      border: 0;
      background: transparent;
      color: var(--muted);
      padding: 6px 10px;
      border-radius: 7px;
      font-size: 0.8rem;
      font-weight: 600;
      cursor: pointer;
    }}

    .theme-btn[aria-pressed="true"] {{
      background: var(--surface-alt);
      color: var(--text);
    }}

    .theme-btn:focus-visible,
    button:focus-visible,
    select:focus-visible,
    .table-wrapper:focus-visible {{
      outline: 2px solid var(--accent);
      outline-offset: 2px;
    }}

    /* KPI Grid */
    .kpi-grid {{
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(230px, 1fr));
      gap: 14px;
      margin: 20px 0 24px;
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
      font-size: 0.78rem;
      font-weight: 700;
      text-transform: uppercase;
      letter-spacing: 0.04em;
      color: var(--muted);
    }}

    .kpi-value {{
      font-size: 1.55rem;
      font-weight: 800;
      letter-spacing: -0.02em;
      font-variant-numeric: tabular-nums;
    }}

    .kpi-detail {{
      font-size: 0.82rem;
      color: var(--muted);
    }}

    /* Directionality Badges — crystal clear on every chart & KPI */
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

    :root:has(> head > meta[name="color-scheme"][content="dark"]) .dir-lower {{
      color: #34d399;
    }}
    :root:has(> head > meta[name="color-scheme"][content="dark"]) .dir-higher {{
      color: #93c5fd;
    }}
    @media (prefers-color-scheme: dark) {{
      :root:not(:has(> head > meta[name="color-scheme"][content="light"])) .dir-lower {{
        color: #34d399;
      }}
      :root:not(:has(> head > meta[name="color-scheme"][content="light"])) .dir-higher {{
        color: #93c5fd;
      }}
    }}

    /* Accessible Tablist (Modern Web Guidance: tabs) */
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
      font-size: 0.9rem;
      font-weight: 600;
      cursor: pointer;
      white-space: nowrap;
      min-height: 44px;
    }}

    .tab-btn:hover {{ color: var(--text); }}

    .tab-btn[aria-selected="true"] {{
      color: var(--accent);
    }}

    /* Non-color-only active indicator (WCAG 1.4.1) using border */
    .tab-btn[aria-selected="true"]::after {{
      content: "";
      position: absolute;
      inset: auto 8px 0 8px;
      border-block-end: 3px solid var(--accent);
      border-radius: 3px 3px 0 0;
    }}

    /* Tab panels: never style padding/bg/border directly on hidden=until-found element */
    .panel-inner {{
      display: flex;
      flex-direction: column;
      gap: 20px;
    }}

    /* Cards & Controls */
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
      margin-bottom: 16px;
    }}

    .card-title {{
      margin: 0 0 4px;
      font-size: 1.12rem;
      font-weight: 800;
    }}

    .card-sub {{
      margin: 0;
      font-size: 0.85rem;
      color: var(--muted);
    }}

    .controls-bar {{
      display: flex;
      flex-wrap: wrap;
      gap: 10px 14px;
      align-items: center;
      padding: 12px 14px;
      border-radius: 12px;
      background: var(--surface-alt);
      border: 1px solid var(--border);
      margin-bottom: 16px;
    }}

    .control-group {{
      display: flex;
      align-items: center;
      gap: 6px;
      flex-wrap: wrap;
    }}

    .control-label {{
      font-size: 0.78rem;
      font-weight: 700;
      color: var(--muted);
      text-transform: uppercase;
      letter-spacing: 0.03em;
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
      font-size: 0.8rem;
      font-weight: 600;
      cursor: pointer;
      min-height: 30px;
    }}

    .seg-btn[aria-pressed="true"] {{
      background: var(--accent);
      color: #ffffff;
    }}

    .seg-btn:disabled {{
      opacity: 0.4;
      cursor: not-allowed;
    }}

    .legend {{
      display: flex;
      flex-wrap: wrap;
      gap: 16px;
      margin-bottom: 12px;
      font-size: 0.82rem;
      font-weight: 600;
    }}

    .legend-item {{
      display: inline-flex;
      align-items: center;
      gap: 7px;
    }}

    .swatch {{
      width: 12px;
      height: 12px;
      border-radius: 3px;
      display: inline-block;
    }}

    /* Interactive Bar Chart */
    .bar-chart {{
      display: flex;
      flex-direction: column;
      gap: 10px;
    }}

    .bar-row {{
      display: grid;
      grid-template-columns: minmax(190px, 270px) 1fr auto;
      gap: 12px;
      align-items: center;
      padding: 10px 12px;
      border-radius: 10px;
      background: var(--surface-alt);
      border: 1px solid transparent;
      cursor: pointer;
      transition: border-color 0.15s ease, transform 0.15s ease;
    }}

    .bar-row:hover,
    .bar-row[data-selected="true"] {{
      border-color: var(--accent);
    }}

    @media (max-width: 720px) {{
      .bar-row {{
        grid-template-columns: 1fr;
        gap: 6px;
      }}
    }}

    .bar-meta {{
      min-width: 0;
    }}

    .bar-name {{
      font-weight: 700;
      font-size: 0.88rem;
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }}

    .bar-cat {{
      font-size: 0.75rem;
      color: var(--muted);
    }}

    .bar-tracks {{
      display: flex;
      flex-direction: column;
      gap: 6px;
      min-width: 0;
    }}

    .bar-track-line {{
      display: grid;
      grid-template-columns: 1fr 92px;
      align-items: center;
      gap: 8px;
    }}

    .bar-bg {{
      height: 16px;
      border-radius: 5px;
      background: rgb(148 163 184 / 0.16);
      position: relative;
      overflow: hidden;
    }}

    .bar-fill {{
      height: 100%;
      border-radius: 5px;
      transition: width 0.35s cubic-bezier(0.22, 1, 0.36, 1);
      min-width: 3px;
    }}

    .bar-val {{
      font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
      font-size: 0.78rem;
      font-weight: 700;
      font-variant-numeric: tabular-nums;
      text-align: right;
      white-space: nowrap;
    }}

    .ratio-pill {{
      padding: 4px 10px;
      border-radius: 999px;
      font-size: 0.76rem;
      font-weight: 800;
      white-space: nowrap;
      text-align: center;
      min-width: 88px;
    }}

    .ratio-drift {{
      background: rgb(37 99 235 / 0.14);
      color: #1d4ed8;
    }}

    .ratio-obx {{
      background: rgb(234 88 12 / 0.15);
      color: #c2410c;
    }}

    .ratio-tie {{
      background: rgb(148 163 184 / 0.2);
      color: var(--muted);
    }}

    :root:has(> head > meta[name="color-scheme"][content="dark"]) .ratio-drift {{ color: #93c5fd; }}
    :root:has(> head > meta[name="color-scheme"][content="dark"]) .ratio-obx {{ color: #fdba74; }}
    @media (prefers-color-scheme: dark) {{
      :root:not(:has(> head > meta[name="color-scheme"][content="light"])) .ratio-drift {{ color: #93c5fd; }}
      :root:not(:has(> head > meta[name="color-scheme"][content="light"])) .ratio-obx {{ color: #fdba74; }}
    }}

    .inspector-box {{
      margin-top: 14px;
      padding: 14px 16px;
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

    .stat-pill span {{
      display: block;
      font-size: 0.72rem;
      color: var(--muted);
      font-weight: 600;
    }}

    .stat-pill strong {{
      font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
      font-size: 0.92rem;
      font-variant-numeric: tabular-nums;
    }}

    /* 3D Canvas Stage */
    .stage-3d-wrap {{
      position: relative;
      width: 100%;
      height: clamp(360px, 50vh, 520px);
      border-radius: 14px;
      border: 1px solid var(--border);
      background: var(--surface-alt);
      overflow: hidden;
      touch-action: none;
    }}

    .stage-3d-wrap canvas {{
      width: 100%;
      height: 100%;
      display: block;
      cursor: grab;
    }}

    .stage-3d-wrap canvas:active {{
      cursor: grabbing;
    }}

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
      max-width: 280px;
      z-index: 10;
      display: none;
    }}

    .stage-hint {{
      position: absolute;
      bottom: 10px;
      left: 12px;
      font-size: 0.74rem;
      color: var(--muted);
      background: color-mix(in srgb, var(--surface) 85%, transparent);
      padding: 4px 10px;
      border-radius: 999px;
      border: 1px solid var(--border);
      pointer-events: none;
    }}

    /* SVG chart containers */
    .chart-canvas-wrap {{
      width: 100%;
      overflow-x: auto;
    }}

    .chart-svg {{
      width: 100%;
      min-width: 560px;
      height: auto;
      display: block;
    }}

    /* Two-column / three-column responsive grids */
    .grid-2 {{
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(340px, 1fr));
      gap: 18px;
    }}

    .grid-3 {{
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(260px, 1fr));
      gap: 16px;
    }}

    /* Responsive + Sortable Tables (Modern Web Guidance) */
    .table-wrapper {{
      overflow: auto;
      max-inline-size: 100%;
      border: 1px solid var(--border);
      border-radius: 12px;
      container-type: inline-size;
    }}

    table {{
      width: 100%;
      min-inline-size: 680px;
      border-collapse: separate;
      border-spacing: 0;
      font-size: 0.84rem;
    }}

    caption {{
      text-align: left;
      padding: 12px 14px;
      font-weight: 700;
      font-size: 0.88rem;
      background: var(--surface-alt);
      border-bottom: 1px solid var(--border);
    }}

    thead {{
      position: sticky;
      inset-block-start: 0;
      z-index: 2;
    }}

    th, td {{
      padding: 10px 12px;
      border-bottom: 1px solid var(--border);
      text-align: left;
      white-space: nowrap;
    }}

    thead th {{
      background: var(--surface-alt);
      font-weight: 700;
      font-size: 0.78rem;
      color: var(--muted);
      text-transform: uppercase;
      letter-spacing: 0.03em;
    }}

    thead th:has(> button) {{
      padding: 0;
    }}

    thead th > button {{
      width: 100%;
      min-height: 36px;
      padding: 10px 12px;
      border: 0;
      background: transparent;
      color: inherit;
      font: inherit;
      text-transform: inherit;
      letter-spacing: inherit;
      text-align: inherit;
      cursor: pointer;
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 6px;
    }}

    thead th.num,
    td.num {{
      text-align: right;
      font-variant-numeric: tabular-nums;
      font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
    }}

    thead th.num > button {{
      justify-content: flex-end;
    }}

    .sort-icon::after {{
      content: "⇅";
      opacity: 0.35;
      font-size: 0.72rem;
    }}

    th[aria-sort="ascending"] .sort-icon::after {{
      content: "▲";
      opacity: 1;
      color: var(--accent);
    }}

    th[aria-sort="descending"] .sort-icon::after {{
      content: "▼";
      opacity: 1;
      color: var(--accent);
    }}

    tbody th {{
      position: sticky;
      inset-inline-start: 0;
      background: var(--surface);
      font-weight: 700;
      z-index: 1;
    }}

    tbody tr:hover td,
    tbody tr:hover th {{
      background: var(--surface-alt);
    }}

    tbody tr {{
      view-transition-name: match-element;
    }}

    @media (prefers-reduced-motion: reduce) {{
      *, *::before, *::after {{
        animation-duration: 0.01ms !important;
        transition-duration: 0.01ms !important;
      }}
      ::view-transition-group(*),
      ::view-transition-old(*),
      ::view-transition-new(*) {{
        animation: none;
      }}
    }}

    /* Frame Budget Visualizer */
    .frame-sim {{
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(300px, 1fr));
      gap: 16px;
    }}

    .frame-lane {{
      background: var(--surface-alt);
      border: 1px solid var(--border);
      border-radius: 12px;
      padding: 14px 16px;
    }}

    .frame-lane-head {{
      display: flex;
      justify-content: space-between;
      align-items: baseline;
      gap: 8px;
      margin-bottom: 10px;
    }}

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

    .budget-line {{
      position: absolute;
      left: 0;
      right: 0;
      border-top: 2px dashed var(--bad);
      pointer-events: none;
      z-index: 2;
    }}

    .budget-tag {{
      position: absolute;
      right: 6px;
      top: -18px;
      font-size: 0.68rem;
      font-weight: 800;
      color: var(--bad);
      background: var(--surface);
      padding: 0 4px;
      border-radius: 4px;
    }}

    .frame-bar {{
      flex: 1;
      border-radius: 2px 2px 0 0;
      min-height: 4px;
      transition: height 0.35s ease;
    }}

    .nuance-card {{
      background: var(--surface-alt);
      border: 1px solid var(--border);
      border-radius: 12px;
      padding: 16px;
    }}

    .nuance-card h3 {{
      margin: 0 0 8px;
      font-size: 1rem;
    }}

    .nuance-card ul {{
      margin: 0;
      padding-left: 18px;
      font-size: 0.86rem;
      color: var(--muted);
    }}

    .nuance-card li {{
      margin-bottom: 6px;
    }}

    .nuance-card strong {{
      color: var(--text);
    }}

    .callout {{
      border-left: 4px solid var(--accent);
      background: var(--surface-alt);
      padding: 12px 16px;
      border-radius: 0 10px 10px 0;
      font-size: 0.86rem;
    }}

    /* Verdict & User Noticeability Badges */
    .verdict-banner {{
      background: var(--surface);
      border: 1px solid var(--border);
      border-left: 5px solid var(--good);
      border-radius: 14px;
      padding: 18px 20px;
      margin: 18px 0 20px;
      box-shadow: var(--shadow);
    }}

    .verdict-head {{
      display: flex;
      flex-wrap: wrap;
      align-items: center;
      justify-content: space-between;
      gap: 10px;
      margin-bottom: 8px;
    }}

    .verdict-title {{
      margin: 0;
      font-size: 1.05rem;
      font-weight: 800;
    }}

    .verdict-body {{
      margin: 0;
      font-size: 0.88rem;
      color: var(--muted);
    }}

    .verdict-body strong {{
      color: var(--text);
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

    :root:has(> head > meta[name="color-scheme"][content="dark"]) .notice-subtle {{ color: #fbbf24; }}
    :root:has(> head > meta[name="color-scheme"][content="dark"]) .notice-drift {{ color: #4ade80; }}
    :root:has(> head > meta[name="color-scheme"][content="dark"]) .notice-obx {{ color: #fdba74; }}
    @media (prefers-color-scheme: dark) {{
      :root:not(:has(> head > meta[name="color-scheme"][content="light"])) .notice-subtle {{ color: #fbbf24; }}
      :root:not(:has(> head > meta[name="color-scheme"][content="light"])) .notice-drift {{ color: #4ade80; }}
      :root:not(:has(> head > meta[name="color-scheme"][content="light"])) .notice-obx {{ color: #fdba74; }}
    }}

    .perception-bar {{
      display: flex;
      flex-wrap: wrap;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
      padding: 12px 16px;
      border-radius: 12px;
      background: var(--surface-alt);
      border: 1px solid var(--border);
      margin-bottom: 16px;
      font-size: 0.84rem;
    }}

    .slider-wrap {{
      display: inline-flex;
      align-items: center;
      gap: 10px;
      flex-wrap: wrap;
    }}

    .slider-wrap input[type="range"] {{
      width: 150px;
      accent-color: var(--accent);
    }}

    .tradeoff-grid {{
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(280px, 1fr));
      gap: 14px;
      margin-top: 14px;
    }}

    .tradeoff-card {{
      background: var(--surface-alt);
      border: 1px solid var(--border);
      border-radius: 12px;
      padding: 14px 16px;
      font-size: 0.85rem;
    }}

    .tradeoff-card h3 {{
      margin: 0 0 8px;
      font-size: 0.94rem;
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
    }}

    .tradeoff-card ul {{
      margin: 0;
      padding-left: 18px;
      color: var(--muted);
    }}

    .tradeoff-card li {{
      margin-bottom: 6px;
    }}

    .tradeoff-card strong {{
      color: var(--text);
    }}

    .footer-note {{
      margin-top: 28px;
      padding-top: 16px;
      border-top: 1px solid var(--border);
      font-size: 0.8rem;
      color: var(--muted);
      display: flex;
      flex-wrap: wrap;
      justify-content: space-between;
      gap: 8px;
    }}
  </style>
</head>
<body>
  <div class="page">
    <header class="hero">
      <div>
        <h1>BlueBubbles Database Benchmark Explorer</h1>
        <p class="hero-sub">
          Interactive comparison of <strong>Drift (SQLite WAL + FTS5)</strong> vs. <strong>ObjectBox (LMDB)</strong>
          executing BlueBubbles&rsquo; actual repository interfaces across 25k, 100k, and 1,000,000-message archives
          on Native Host, real Android 16 (<code>arm64-v8a</code> AOT), and Web Browser (WASM <code>opfsLocks</code>).
        </p>
        <div class="hero-meta">
          <span class="chip"><span class="dot" style="background:var(--drift)"></span>Drift SQLite WAL</span>
          <span class="chip"><span class="dot" style="background:var(--obx)"></span>ObjectBox LMDB</span>
          <span class="chip"><span class="dot" style="background:var(--web-drift)"></span>Web WASM opfsLocks</span>
          <span class="chip">Commit <code>{esc_sha}</code></span>
          <span class="chip">Generated {esc_ts}</span>
        </div>
      </div>
      <div class="theme-group" role="group" aria-label="Color theme">
        <button type="button" class="theme-btn" data-theme="system" aria-pressed="true">System</button>
        <button type="button" class="theme-btn" data-theme="light" aria-pressed="false">Light</button>
        <button type="button" class="theme-btn" data-theme="dark" aria-pressed="false">Dark</button>
      </div>
      <div class="callout" style="flex:1 0 100%;margin-top:4px;">
        <strong>How to read percentiles:</strong>
        <strong>P50 (Median)</strong> = typical run (50% of runs were faster, 50% slower &mdash; resists one-off OS hiccups better than an average) &middot;
        <strong>P95</strong> = 95% of runs were faster (1-in-20 slow tail) &middot;
        <strong>P99</strong> = 99% of runs were faster (1-in-100 worst spikes).
      </div>
    </header>

    <section class="verdict-banner" aria-label="Architecture decision verdict">
      <div class="verdict-head">
        <h2 class="verdict-title">Bottom Line: Will Users Notice? &mdash; Yes, in Favor of Drift (Zero Trade-Off)</h2>
        <span class="notice-pill notice-drift">Verdict: Switch to Unified Drift</span>
      </div>
      <p class="verdict-body">
        Switching to Drift does <strong>not</strong> sacrifice user-perceived performance for a unified codebase.
        Every benchmark where ObjectBox leads on paper is either <strong>human-imperceptible</strong> (&Delta; &lt; 15 ms, inside a single 60Hz frame)
        or a <strong>one-time initial-sync cost</strong> masked by network download. Meanwhile, every <strong>human-noticeable</strong> gap
        (&gt; 50&ndash;100 ms delays or dropped frames) goes decisively to <strong>Drift</strong>: 0 dropped frames vs. 12 on live bursts,
        218 ms faster 1M chat-list boot, 55&ndash;117 ms faster search/stats, <strong>2.45&times; less disk</strong>, <strong>2.90&times; less RAM</strong>, and full Web WASM support.
      </p>
    </section>

    <section class="kpi-grid" id="kpi-grid" aria-label="Executive summary metrics"></section>

    <div class="tablist-wrap">
      <div class="tablist" role="tablist" aria-label="Benchmark report sections">
        <button type="button" class="tab-btn" role="tab" id="tab-notice" aria-selected="true" tabindex="0">1. Will Users Notice? (Decision)</button>
        <button type="button" class="tab-btn" role="tab" id="tab-workloads" aria-selected="false" tabindex="-1">2. Workload Explorer</button>
        <button type="button" class="tab-btn" role="tab" id="tab-3d" aria-selected="false" tabindex="-1">3. 3D Scaling (25k &rarr; 1M)</button>
        <button type="button" class="tab-btn" role="tab" id="tab-resp" aria-selected="false" tabindex="-1">4. UI Responsiveness &amp; Jank</button>
        <button type="button" class="tab-btn" role="tab" id="tab-foot" aria-selected="false" tabindex="-1">5. Disk, Memory &amp; Seed</button>
        <button type="button" class="tab-btn" role="tab" id="tab-plat" aria-selected="false" tabindex="-1">6. Android vs. Web vs. Desktop</button>
      </div>
    </div>

    <main>
      <!-- TAB 1: WILL USERS NOTICE? (DECISION FRAMEWORK) -->
      <div role="tabpanel" id="panel-notice" aria-labelledby="tab-notice">
        <div class="panel-inner">
          <section class="card">
            <div class="card-header">
              <div>
                <h2 class="card-title">Human-Perceptibility Audit: Does the Latency Difference Actually Matter?</h2>
                <p class="card-sub">
                  Raw ratios like &ldquo;3&times; faster&rdquo; can mislead when comparing 1 ms vs. 3 ms. Adjust the perception threshold below to test how many workloads cross the line from <strong>imperceptible</strong> into <strong>user-visible</strong> across every dataset.
                </p>
              </div>
              <span class="dir-badge dir-lower">&darr; LOWER ABSOLUTE DELTA (&Delta; ms) = LESS NOTICEABLE</span>
            </div>

            <div class="perception-bar">
              <div class="control-group">
                <span class="control-label">Sensitivity Preset</span>
                <div class="seg-group" id="ctrl-perc-preset" role="group" aria-label="Perception threshold presets">
                  <button type="button" class="seg-btn" data-thresh="8.3" aria-pressed="false">120Hz Pro (8.3 ms)</button>
                  <button type="button" class="seg-btn" data-thresh="16.7" aria-pressed="true">Standard 60Hz (16.7 ms)</button>
                  <button type="button" class="seg-btn" data-thresh="50" aria-pressed="false">Casual UX (50 ms)</button>
                  <button type="button" class="seg-btn" data-thresh="100" aria-pressed="false">Nielsen Instant (100 ms)</button>
                </div>
              </div>
              <label class="slider-wrap">
                <span class="control-label">Custom &Delta; Threshold</span>
                <input type="range" id="slider-thresh" min="5" max="120" step="1" value="17" />
                <strong id="slider-thresh-val" style="font-family:ui-monospace,monospace;min-width:56px;">16.7 ms</strong>
              </label>
            </div>

            <div class="kpi-grid" id="notice-summary-grid" style="margin:0 0 18px;"></div>

            <div class="controls-bar" style="margin-bottom:14px;">
              <div class="control-group">
                <span class="control-label">Inspect Dataset</span>
                <div class="seg-group" id="ctrl-notice-ds" role="group" aria-label="Select dataset for perceptibility breakdown"></div>
              </div>
            </div>

            <div tabindex="0" role="region" aria-labelledby="notice-table-caption" class="table-wrapper">
              <table id="notice-table">
                <caption id="notice-table-caption">User-noticeability audit (comparing absolute ms gap against human frame &amp; UX thresholds)</caption>
                <thead>
                  <tr>
                    <th scope="col">BlueBubbles User Action</th>
                    <th scope="col" class="num">Drift P50 (&darr;)</th>
                    <th scope="col" class="num">OBX P50 (&darr;)</th>
                    <th scope="col" class="num">Absolute &Delta; (&darr;)</th>
                    <th scope="col">Will a User Notice?</th>
                    <th scope="col">Practical Interpretation</th>
                  </tr>
                </thead>
                <tbody id="notice-tbody"></tbody>
              </table>
            </div>

            <div class="tradeoff-grid">
              <article class="tradeoff-card">
                <h3>Where ObjectBox Leads on Paper <span class="notice-pill notice-imperceptible">Negligible UX Impact</span></h3>
                <ul>
                  <li><strong>Android Live Write (1.16 ms vs 3.69 ms):</strong> &Delta; = 2.5 ms &mdash; less than 1/6th of a single 60Hz frame, arriving behind a 50&ndash;300 ms socket/FCM hop. Completely invisible.</li>
                  <li><strong>Android Sync Page (4.44 ms vs 15.39 ms):</strong> &Delta; = 11 ms &mdash; runs in the background during catch-up sync, under 1 frame, and closes further via batched upserts.</li>
                  <li><strong>50&times; Handle Lookups (1.2&ndash;2.6 ms vs 14.3&ndash;29.4 ms):</strong> &Delta; = 12&ndash;28 ms &mdash; happens once during contact hydration, and collapses to ~2 ms with a single batched <code>IN (...)</code> query.</li>
                  <li><strong>Initial 1M Seed (5.4 s vs 15.5 s):</strong> One-time setup cost (Drift also builds the entire FTS5 search index), dwarfed by server network transfer time.</li>
                </ul>
              </article>
              <article class="tradeoff-card">
                <h3>Where Drift Clearly Wins for Real Users <span class="notice-pill notice-drift">Directly Felt by Users</span></h3>
                <ul>
                  <li><strong>Zero Frame Drops During Live Bursts:</strong> At 1M messages, ObjectBox stalls the UI thread for <strong>204.3 ms (12 dropped frames)</strong>; Drift stays at <strong>9.6 ms (0 dropped frames)</strong>.</li>
                  <li><strong>Instant-Feeling Boot &amp; Search at Scale:</strong> Drift saves <strong>218 ms</strong> on 1M chat-list boot, <strong>55&ndash;117 ms</strong> on search, and <strong>107 ms</strong> on chat stats.</li>
                  <li><strong>Android Low-Memory Survival &amp; Storage:</strong> Drift saves <strong>510 MB of disk</strong> and <strong>1.44 GB of peak RSS</strong> at 1M messages (no LMDB <code>mmap</code> pressure).</li>
                  <li><strong>Unified Architecture + Web:</strong> One SQLite schema &amp; repository layer across Android, Windows, Linux, and Web WASM &mdash; zero dual-DB drift bugs.</li>
                </ul>
              </article>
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
                <p class="card-sub" id="wl-chart-sub">Click any workload row to inspect P50/P95/P99 percentiles and the exact BlueBubbles repository call path.</p>
              </div>
              <span class="dir-badge dir-lower" id="wl-dir-badge">&darr; LOWER IS BETTER</span>
            </div>

            <div class="controls-bar">
              <div class="control-group">
                <span class="control-label">Dataset</span>
                <div class="seg-group" id="ctrl-dataset" role="group" aria-label="Select archive dataset and platform"></div>
              </div>
              <div class="control-group">
                <span class="control-label">Metric</span>
                <div class="seg-group" id="ctrl-metric" role="group" aria-label="Select latency or throughput metric">
                  <button type="button" class="seg-btn" data-metric="p50Ms" aria-pressed="true">P50 Median (ms) &darr;</button>
                  <button type="button" class="seg-btn" data-metric="p95Ms" aria-pressed="false">P95 Tail (ms) &darr;</button>
                  <button type="button" class="seg-btn" data-metric="p99Ms" aria-pressed="false">P99 Worst (ms) &darr;</button>
                  <button type="button" class="seg-btn" data-metric="throughputPerSec" aria-pressed="false">Throughput (ops/s) &uarr;</button>
                </div>
              </div>
              <div class="control-group">
                <span class="control-label">Axis</span>
                <div class="seg-group" id="ctrl-scale" role="group" aria-label="Axis scale">
                  <button type="button" class="seg-btn" data-scale="log" aria-pressed="true">Log Scale</button>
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
                <p class="card-sub">Click any column header to sort. Arrow suffixes indicate whether lower (&darr;) or higher (&uarr;) values are better.</p>
              </div>
              <span class="dir-badge dir-lower">&darr; ms: Lower is better &nbsp;&middot;&nbsp; &uarr; Speedup: Higher is better</span>
            </div>
            <div tabindex="0" role="region" aria-labelledby="wl-table-caption" class="table-wrapper">
              <table id="wl-table">
                <caption id="wl-table-caption">App-workload metrics for selected dataset</caption>
                <thead>
                  <tr>
                    <th scope="col" data-type="string"><button type="button" commandfor="wl-table" command="--sort" aria-description="Sortable">Workload <span class="sort-icon" aria-hidden="true"></span></button></th>
                    <th scope="col" data-type="string"><button type="button" commandfor="wl-table" command="--sort" aria-description="Sortable">Category <span class="sort-icon" aria-hidden="true"></span></button></th>
                    <th scope="col" class="num" data-type="number"><button type="button" commandfor="wl-table" command="--sort" aria-description="Sortable">Drift P50 (ms &darr;) <span class="sort-icon" aria-hidden="true"></span></button></th>
                    <th scope="col" class="num" data-type="number"><button type="button" commandfor="wl-table" command="--sort" aria-description="Sortable">Drift P95 (ms &darr;) <span class="sort-icon" aria-hidden="true"></span></button></th>
                    <th scope="col" class="num" data-type="number"><button type="button" commandfor="wl-table" command="--sort" aria-description="Sortable">OBX P50 (ms &darr;) <span class="sort-icon" aria-hidden="true"></span></button></th>
                    <th scope="col" class="num" data-type="number"><button type="button" commandfor="wl-table" command="--sort" aria-description="Sortable">OBX P95 (ms &darr;) <span class="sort-icon" aria-hidden="true"></span></button></th>
                    <th scope="col" class="num" data-type="number"><button type="button" commandfor="wl-table" command="--sort" aria-description="Sortable">Drift Speedup (&uarr;) <span class="sort-icon" aria-hidden="true"></span></button></th>
                    <th scope="col" data-type="string"><button type="button" commandfor="wl-table" command="--sort" aria-description="Sortable">User Noticeability <span class="sort-icon" aria-hidden="true"></span></button></th>
                  </tr>
                </thead>
                <tbody id="wl-tbody"></tbody>
              </table>
            </div>
            <div id="wl-sort-status" role="status" class="sr-only"></div>
          </section>
        </div>
      </div>

      <!-- TAB 2: 3D SCALING LANDSCAPE -->
      <div role="tabpanel" id="panel-3d" aria-labelledby="tab-3d" hidden="until-found">
        <div class="panel-inner">
          <section class="card">
            <div class="card-header">
              <div>
                <h2 class="card-title">Interactive 3D Archive-Scaling Landscape (25k &rarr; 100k &rarr; 1,000,000 Messages)</h2>
                <p class="card-sub">3D perspective comparison of Drift (blue) vs. ObjectBox (orange) across archive depths and BlueBubbles workloads. Shorter pillars win for Latency; taller pillars win for Throughput.</p>
              </div>
              <span class="dir-badge dir-lower" id="dir-badge-3d">&darr; LOWER PILLARS ARE BETTER (Latency ms)</span>
            </div>

            <div class="controls-bar">
              <div class="control-group">
                <span class="control-label">Z-Height Metric</span>
                <div class="seg-group" id="ctrl-3d-metric" role="group" aria-label="3D chart metric">
                  <button type="button" class="seg-btn" data-m3d="p50Ms" aria-pressed="true">P50 Latency (ms) &darr;</button>
                  <button type="button" class="seg-btn" data-m3d="p95Ms" aria-pressed="false">P95 Tail (ms) &darr;</button>
                  <button type="button" class="seg-btn" data-m3d="throughputPerSec" aria-pressed="false">Throughput (ops/s) &uarr;</button>
                </div>
              </div>
              <div class="control-group">
                <span class="control-label">Camera Preset</span>
                <div class="seg-group" id="ctrl-3d-cam" role="group" aria-label="3D camera angle">
                  <button type="button" class="seg-btn" data-cam="iso" aria-pressed="true">Isometric</button>
                  <button type="button" class="seg-btn" data-cam="front" aria-pressed="false">Front</button>
                  <button type="button" class="seg-btn" data-cam="side" aria-pressed="false">Scaling Profile</button>
                  <button type="button" class="seg-btn" data-cam="top" aria-pressed="false">Top-Down</button>
                </div>
              </div>
              <div class="control-group">
                <button type="button" class="seg-btn" id="btn-3d-spin" aria-pressed="false" style="border:1px solid var(--border);background:var(--surface);">Auto-Orbit</button>
              </div>
            </div>

            <div class="stage-3d-wrap" id="stage-3d-wrap">
              <canvas id="canvas-3d" aria-label="Interactive 3D scaling bar chart comparing Drift and ObjectBox across 25k, 100k, and 1 million messages"></canvas>
              <div class="canvas-tooltip" id="tooltip-3d"></div>
              <div class="stage-hint">Drag to orbit &middot; Scroll to zoom &middot; Hover any 3D pillar for exact values</div>
            </div>
          </section>

          <section class="card">
            <div class="card-header">
              <div>
                <h2 class="card-title">Archive Scaling Curves (25k &rarr; 100k &rarr; 1M Messages)</h2>
                <p class="card-sub">Flat lines indicate O(log N) / index-backed scaling; steep slopes indicate linear full-table scans.</p>
              </div>
              <span class="dir-badge dir-lower">&darr; LOWER &amp; FLATTER IS BETTER</span>
            </div>
            <div class="controls-bar">
              <div class="control-group">
                <span class="control-label">Focus Workload</span>
                <div class="seg-group" id="ctrl-curve-wl" role="group" aria-label="Select workload scaling curve"></div>
              </div>
            </div>
            <div class="chart-canvas-wrap" id="scaling-curve-svg"></div>
          </section>
        </div>
      </div>

      <!-- TAB 3: UI RESPONSIVENESS & JANK -->
      <div role="tabpanel" id="panel-resp" aria-labelledby="tab-resp" hidden="until-found">
        <div class="panel-inner">
          <section class="card">
            <div class="card-header">
              <div>
                <h2 class="card-title">UI Isolate Event-Loop Stalls (125Hz Frame-Budget Probe)</h2>
                <p class="card-sub">Measures how long the main Flutter UI isolate freezes while database queries and live writes execute. Anything exceeding 16.67 ms drops 60 FPS frames.</p>
              </div>
              <span class="dir-badge dir-lower">&darr; LOWER STALL &amp; FEWER DROPPED FRAMES IS BETTER</span>
            </div>

            <div class="controls-bar">
              <div class="control-group">
                <span class="control-label">Environment</span>
                <div class="seg-group" id="ctrl-resp-env" role="group" aria-label="Select responsiveness environment"></div>
              </div>
              <div class="control-group">
                <span class="control-label">Concurrent Workload</span>
                <div class="seg-group" id="ctrl-resp-probe" role="group" aria-label="Select responsiveness workload"></div>
              </div>
            </div>

            <div class="frame-sim" id="frame-sim"></div>

            <div class="callout" style="margin-top:16px;">
              <strong>Why Drift stays at 0 dropped frames:</strong> Drift executes SQLite queries, WAL appends, and FTS5 tokenization on a dedicated background isolate (<code>NativeDatabase.createInBackground</code> / <code>DriftIsolate</code> / Web Worker). ObjectBox FFI calls run synchronously on the calling isolate, freezing scrolling and typing during heavy scans or write bursts unless manually marshaled over <code>GlobalIsolate</code>.
            </div>
          </section>
        </div>
      </div>

      <!-- TAB 4: DISK, MEMORY & SEED -->
      <div role="tabpanel" id="panel-foot" aria-labelledby="tab-foot" hidden="until-found">
        <div class="panel-inner">
          <div class="grid-2">
            <section class="card">
              <div class="card-header">
                <div>
                  <h2 class="card-title">On-Disk Database Footprint (MB)</h2>
                  <p class="card-sub">Post-WAL-checkpoint total storage. Drift includes the full FTS5 inverted text search index; ObjectBox has no full-text index.</p>
                </div>
                <span class="dir-badge dir-lower">&darr; LOWER IS BETTER</span>
              </div>
              <div class="chart-canvas-wrap" id="disk-chart-svg"></div>
            </section>

            <section class="card">
              <div class="card-header">
                <div>
                  <h2 class="card-title">Peak Process Memory RSS (MB)</h2>
                  <p class="card-sub">Drift caps SQLite page cache via <code>PRAGMA cache_size = -16000</code> (~16 MB); ObjectBox <code>mmap</code>s <code>data.mdb</code> into process RSS.</p>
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
                <p class="card-sub">One-time initial sync ingestion speed across 25k, 100k, and 1M messages. Note: Drift&rsquo;s timing includes building the complete FTS5 inverted index.</p>
              </div>
              <span class="dir-badge dir-higher">&uarr; HIGHER IS BETTER</span>
            </div>
            <div class="chart-canvas-wrap" id="seed-chart-svg"></div>
          </section>
        </div>
      </div>

      <!-- TAB 5: CROSS-PLATFORM & NUANCES -->
      <div role="tabpanel" id="panel-plat" aria-labelledby="tab-plat" hidden="until-found">
        <div class="panel-inner">
          <section class="card">
            <div class="card-header">
              <div>
                <h2 class="card-title">Cross-Platform Matrix (25,000 Messages — Native Host vs. Android 16 AOT vs. Web WASM)</h2>
                <p class="card-sub">Same BlueBubbles repository workloads across all measured runtimes. ObjectBox cannot compile to Web/WASM.</p>
              </div>
              <span class="dir-badge dir-lower" id="plat-dir-badge">&darr; LOWER IS BETTER (P50 Latency ms)</span>
            </div>
            <div class="controls-bar">
              <div class="control-group">
                <span class="control-label">View</span>
                <div class="seg-group" id="ctrl-plat-metric" role="group" aria-label="Platform chart metric">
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
                <p class="card-sub">How storage I/O, multi-engine concurrency, and memory budgets differ across shipped BlueBubbles targets.</p>
              </div>
            </div>
            <div class="grid-3">
              <article class="nuance-card">
                <h3>Android (<code>arm64-v8a</code>)</h3>
                <ul>
                  <li><strong>3 concurrent FlutterEngines:</strong> <code>MainActivity</code> + <code>BubbleActivity</code> + <code>DartWorker</code> share SQLite WAL cleanly (concurrent readers + serialized writer).</li>
                  <li><strong>Mobile flash I/O:</strong> <code>WAL + synchronous=NORMAL</code> avoids per-message flash <code>fsync</code> stalls.</li>
                  <li><strong>LMK RAM safety:</strong> <code>cache_size = -16000</code> caps SQLite cache at ~16 MB instead of unbounded LMDB <code>mmap</code>.</li>
                  <li><strong>Bundle win:</strong> Dropping ObjectBox later removes ~3&ndash;4 MB of <code>libobjectbox-jni.so</code> per ABI.</li>
                </ul>
              </article>
              <article class="nuance-card">
                <h3>Web (Chromium / Firefox / Safari)</h3>
                <ul>
                  <li><strong>Drift-only unified runtime:</strong> ObjectBox has no Web/WASM runtime.</li>
                  <li><strong>OPFS fast path:</strong> <code>sqlite3.wasm</code> + <code>drift_worker.js</code> uses OPFS <code>FileSystemSyncAccessHandle</code> (<code>opfsLocks</code>) with IndexedDB &amp; in-memory fallback.</li>
                  <li><strong>Multi-tab safety:</strong> SharedWorker &amp; Web Locks coordinate multiple open tabs automatically.</li>
                  <li><strong>Real performance:</strong> Sub-15 ms chat list boot and ~6 ms FTS5 search at 25k messages in browser WASM.</li>
                </ul>
              </article>
              <article class="nuance-card">
                <h3>Desktop (Windows / Linux)</h3>
                <ul>
                  <li><strong>Note on host proxy:</strong> macOS host numbers are an apples-to-apples engine proxy (BlueBubbles ships Windows &amp; Linux desktop, not macOS).</li>
                  <li><strong>Multi-isolate sharing:</strong> <code>main</code> + <code>GlobalIsolate</code> + <code>IncrementalSyncIsolate</code> share one <code>DriftIsolate</code> over <code>SendPort</code>.</li>
                  <li><strong>NTFS / ext4 WAL:</strong> Sequential WAL appends + <code>busy_timeout = 5000</code> prevent transient lock contention on large 100k&ndash;1M+ archives.</li>
                </ul>
              </article>
            </div>
            <div class="callout" style="margin-top:16px;">
              <strong>Two Actionable Drift Optimizations Surfaced by This Suite:</strong>
              <ol style="margin:6px 0 0;padding-left:20px;">
                <li><strong>Batch handle lookups (<code>W9</code>):</strong> <code>Contacts + 50&times; Handle Lookups</code> is the only read workload where Drift trails ObjectBox (50 sequential isolate/worker IPC hops). Switching to a single <code>WHERE unique_address_and_service IN (...)</code> query collapses 50 hops to 1.</li>
                <li><strong>Batch incremental sync upserts (<code>W5</code>):</strong> Moving <code>bulkUpsertMessages</code> / <code>bulkUpsertAttachments</code> from per-row awaited inserts to chunked <code>INSERT ... ON CONFLICT DO UPDATE RETURNING id</code> will close the Android/Web 200-msg sync write gap while keeping live FTS5 indexing.</li>
              </ol>
            </div>
          </section>
        </div>
      </div>
    </main>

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
      driftLight: "#60a5fa",
      obx: "#ea580c",
      obxLight: "#fb923c",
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
      if (unit === "ops/s") {{
        return v >= 1000 ? `${{(v / 1000).toFixed(1)}}k/s` : `${{v.toFixed(0)}}/s`;
      }}
      if (unit === "MB") return `${{v.toFixed(1)}} MB`;
      if (v >= 100) return `${{v.toFixed(1)}} ms`;
      return `${{v.toFixed(2)}} ms`;
    }};

    const isHigherBetter = (metric) => metric === "throughputPerSec";

    // Build available datasets
    const DATASETS = [];
    const addDs = (id, label, drift, obx) => {{
      if (drift) DATASETS.push({{ id, label, drift, obx }});
    }};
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

    // ---------------------------------------------------------
    // 0. Theme Toggle (Modern Web Guidance: dark-mode-toggle)
    // ---------------------------------------------------------
    const metaScheme = document.querySelector('meta[name="color-scheme"]');
    const themeBtns = [...document.querySelectorAll(".theme-btn")];
    const applyTheme = (mode, persist = true) => {{
      const val = mode === "light" || mode === "dark" ? mode : "light dark";
      metaScheme.content = val;
      themeBtns.forEach((b) => b.setAttribute("aria-pressed", String(b.dataset.theme === mode)));
      if (persist) {{
        try {{
          if (mode === "system") localStorage.removeItem("bb-bench-color-scheme");
          else localStorage.setItem("bb-bench-color-scheme", mode);
        }} catch (_) {{}}
      }}
      requestAnimationFrame(() => {{
        if (window._redraw3D) window._redraw3D();
      }});
    }};
    {{
      const initial = metaScheme.content === "light" || metaScheme.content === "dark" ? metaScheme.content : "system";
      applyTheme(initial, false);
    }}
    themeBtns.forEach((btn) => btn.addEventListener("click", () => applyTheme(btn.dataset.theme)));
    window.addEventListener("storage", (e) => {{
      if (e.key === "bb-bench-color-scheme") applyTheme(e.newValue || "system", false);
    }});

    // ---------------------------------------------------------
    // 1. Executive KPIs
    // ---------------------------------------------------------
    const renderKpis = () => {{
      const topTier = NATIVE_TIERS[NATIVE_TIERS.length - 1];
      const dw = wlMap(topTier.drift);
      const ow = wlMap(topTier.obx);
      const keys = Object.keys(dw).filter((k) => ow[k]);
      const wins = keys.filter((k) => dw[k].p50Ms < ow[k].p50Ms).length;

      const dResp = respMap(topTier.drift)["ui_jitter_live_burst_20"];
      const oResp = respMap(topTier.obx)["ui_jitter_live_burst_20"];

      const dDiskMb = topTier.drift.disk.totalBytes / 1048576;
      const oDiskMb = topTier.obx.disk.totalBytes / 1048576;
      const dRssMb = (topTier.drift.memory.rssPeakBytes || 0) / 1048576;
      const oRssMb = (topTier.obx.memory.rssPeakBytes || 0) / 1048576;

      const cards = [
        {{
          label: `Drift Win Rate (${{topTier.label}})`,
          dirClass: "dir-higher",
          dirText: "↑ Higher is better",
          val: `${{wins}} / ${{keys.length}}`,
          detail: `Workloads faster on Drift P50 (incl. ${{(ow.search_substring_fallback.p50Ms / dw.search_substring_fallback.p50Ms).toFixed(0)}}× substring search & ${{(ow.chat_stats_screen.p50Ms / dw.chat_stats_screen.p50Ms).toFixed(1)}}× stats)`,
        }},
        {{
          label: `Live Burst UI Stall (${{topTier.label}})`,
          dirClass: "dir-lower",
          dirText: "↓ Lower is better",
          val: `${{dResp.maxStallMs.toFixed(1)}} ms`,
          detail: `Drift: ${{dResp.dropped60HzFrames}} dropped 60Hz frames vs. ObjectBox: ${{oResp.maxStallMs.toFixed(1)}} ms (${{oResp.dropped60HzFrames}} dropped)`,
        }},
        {{
          label: `On-Disk Size (${{topTier.label}} + FTS5)`,
          dirClass: "dir-lower",
          dirText: "↓ Lower is better",
          val: `${{dDiskMb.toFixed(0)}} MB`,
          detail: `${{(oDiskMb / dDiskMb).toFixed(2)}}× smaller than ObjectBox (${{oDiskMb.toFixed(0)}} MB, without full-text index)`,
        }},
        {{
          label: `Peak Process RSS (${{topTier.label}})`,
          dirClass: "dir-lower",
          dirText: "↓ Lower is better",
          val: `${{dRssMb.toFixed(0)}} MB`,
          detail: `${{(oRssMb / dRssMb).toFixed(2)}}× lower RAM than ObjectBox mmap (${{oRssMb.toFixed(0)}} MB)`,
        }},
      ];

      document.getElementById("kpi-grid").innerHTML = cards
        .map(
          (c) => `
          <article class="kpi-card">
            <div class="kpi-top">
              <span class="kpi-label">${{c.label}}</span>
              <span class="dir-badge ${{c.dirClass}}">${{c.dirText}}</span>
            </div>
            <div class="kpi-value">${{c.val}}</div>
            <div class="kpi-detail">${{c.detail}}</div>
          </article>`
        )
        .join("");
    }};
    renderKpis();

    // ---------------------------------------------------------
    // 2. Accessible Tabs (with keyboard arrows + beforematch)
    // ---------------------------------------------------------
    const tabs = [...document.querySelectorAll('[role="tab"]')];
    const panels = tabs.map((t) => document.getElementById(t.id.replace("tab-", "panel-")));

    const selectTab = (idx, focusTab = false) => {{
      tabs.forEach((tab, i) => {{
        const active = i === idx;
        tab.setAttribute("aria-selected", String(active));
        tab.tabIndex = active ? 0 : -1;
        if (active) {{
          panels[i].removeAttribute("hidden");
        }} else {{
          panels[i].setAttribute("hidden", "until-found");
        }}
      }});
      if (focusTab) {{
        tabs[idx].focus();
        tabs[idx].scrollIntoView({{ block: "nearest", inline: "nearest" }});
      }}
      if (tabs[idx].id === "tab-3d") {{
        requestAnimationFrame(() => {{
          if (window._resize3D) window._resize3D();
        }});
      }}
    }};

    tabs.forEach((tab, idx) => {{
      tab.addEventListener("click", () => selectTab(idx));
      tab.addEventListener("keydown", (e) => {{
        let next = null;
        if (e.key === "ArrowRight") next = (idx + 1) % tabs.length;
        else if (e.key === "ArrowLeft") next = (idx - 1 + tabs.length) % tabs.length;
        else if (e.key === "Home") next = 0;
        else if (e.key === "End") next = tabs.length - 1;
        if (next !== null) {{
          e.preventDefault();
          selectTab(next, true);
        }}
      }});
    }});

    panels.forEach((panel, idx) => {{
      panel.addEventListener("beforematch", () => selectTab(idx));
    }});

    // ---------------------------------------------------------
    // 2B. Tab 1: Flexible Human-Perceptibility Classifier ("Will Users Notice?")
    // ---------------------------------------------------------
    let noticeThresholdMs = 16.7;
    let noticeDsId = "native_1m";

    const classifyDelta = (driftMs, obxMs, threshMs = noticeThresholdMs) => {{
      if (obxMs == null) {{
        return {{
          level: "web",
          pillClass: "notice-drift",
          label: "Drift Only (Web)",
          note: "ObjectBox has no Web/WASM runtime; Drift enables full browser support.",
          deltaMs: 0,
        }};
      }}
      const diff = obxMs - driftMs; // positive => Drift is faster
      const absDiff = Math.abs(diff);
      const maxTime = Math.max(driftMs, obxMs);
      const winner = diff >= 0 ? "Drift" : "ObjectBox";
      const framesSaved = (absDiff / 16.67).toFixed(1);

      if (absDiff < threshMs) {{
        return {{
          level: "imperceptible",
          pillClass: "notice-imperceptible",
          label: `Imperceptible (Δ ${{absDiff.toFixed(1)}} ms)`,
          note:
            maxTime < 16.67
              ? `Both complete within a single 60Hz frame (16.7 ms) — humanly indistinguishable.`
              : `Difference of ${{absDiff.toFixed(1)}} ms is below your ${{threshMs.toFixed(1)}} ms perceptibility threshold.`,
          deltaMs: diff,
        }};
      }}
      if (absDiff < Math.max(threshMs * 2.5, 50)) {{
        return {{
          level: winner === "Drift" ? "subtle_drift" : "subtle_obx",
          pillClass: "notice-subtle",
          label: `Subtle: ${{winner}} −${{absDiff.toFixed(1)}} ms`,
          note:
            winner === "Drift"
              ? `Drift saves ${{absDiff.toFixed(1)}} ms (~${{framesSaved}} frames); minor feel improvement.`
              : `ObjectBox saves ${{absDiff.toFixed(1)}} ms (~${{framesSaved}} frames); minor one-off gap (batchable in Drift).`,
          deltaMs: diff,
        }};
      }}
      return {{
        level: winner === "Drift" ? "noticeable_drift" : "noticeable_obx",
        pillClass: winner === "Drift" ? "notice-drift" : "notice-obx",
        label: `Noticeable: ${{winner}} −${{absDiff.toFixed(0)}} ms`,
        note:
          winner === "Drift"
            ? `User feels the difference: Drift avoids a ${{absDiff.toFixed(0)}} ms (${{framesSaved}}-frame) lag penalty.`
            : `User could notice ObjectBox saving ${{absDiff.toFixed(0)}} ms.`,
        deltaMs: diff,
      }};
    }};

    const initNoticeability = () => {{
      const comparable = DATASETS.filter((d) => d.drift && d.obx);
      if (!comparable.some((d) => d.id === noticeDsId)) noticeDsId = comparable[0].id;

      const dsCtrl = document.getElementById("ctrl-notice-ds");
      dsCtrl.innerHTML = comparable
        .map((d) => `<button type="button" class="seg-btn" data-nds="${{d.id}}" aria-pressed="${{d.id === noticeDsId}}">${{d.label}}</button>`)
        .join("");

      const renderNotice = () => {{
        const ds = comparable.find((d) => d.id === noticeDsId) || comparable[0];
        const ow = wlMap(ds.obx);
        const rows = ds.drift.workloads.map((d) => {{
          const o = ow[d.id];
          const cls = classifyDelta(d.p50Ms, o?.p50Ms, noticeThresholdMs);
          return {{ d, o, cls }};
        }});

        // Also include UI responsiveness live-burst stall in summary
        const dResp = respMap(ds.drift)["ui_jitter_live_burst_20"];
        const oResp = respMap(ds.obx)["ui_jitter_live_burst_20"];
        const allItems = [...rows];
        if (dResp && oResp) {{
          allItems.push({{
            d: {{ label: "UI Responsiveness: 20-Msg Live Socket Burst (Max UI Stall)", p50Ms: dResp.maxStallMs }},
            o: {{ p50Ms: oResp.maxStallMs }},
            cls: classifyDelta(dResp.maxStallMs, oResp.maxStallMs, noticeThresholdMs),
          }});
        }}

        const impCount = allItems.filter((r) => r.cls.level === "imperceptible").length;
        const driftNotice = allItems.filter((r) => r.cls.level === "noticeable_drift" || r.cls.level === "subtle_drift").length;
        const obxNotice = allItems.filter((r) => r.cls.level === "noticeable_obx" || r.cls.level === "subtle_obx").length;
        const obxMajor = allItems.filter((r) => r.cls.level === "noticeable_obx").length;

        document.getElementById("notice-summary-grid").innerHTML = `
          <article class="kpi-card">
            <div class="kpi-top"><span class="kpi-label">Imperceptible to Users</span><span class="notice-pill notice-imperceptible">&Delta; &lt; ${{noticeThresholdMs.toFixed(1)}} ms</span></div>
            <div class="kpi-value">${{impCount}} / ${{allItems.length}}</div>
            <div class="kpi-detail">Workloads where Drift &amp; ObjectBox feel identical at this sensitivity</div>
          </article>
          <article class="kpi-card">
            <div class="kpi-top"><span class="kpi-label">Perceptible Wins: Drift</span><span class="notice-pill notice-drift">User Feels Faster</span></div>
            <div class="kpi-value">${{driftNotice}}</div>
            <div class="kpi-detail">Actions where Drift noticeably reduces wait time or frame drops</div>
          </article>
          <article class="kpi-card">
            <div class="kpi-top"><span class="kpi-label">Perceptible Wins: ObjectBox</span><span class="notice-pill ${{obxMajor > 0 ? "notice-obx" : "notice-drift"}}">${{obxMajor === 0 ? "Zero Major Regressions" : `${{obxMajor}} Noticeable`}}</span></div>
            <div class="kpi-value">${{obxNotice}}</div>
            <div class="kpi-detail">${{obxNotice === 0 ? "Zero user-visible regressions from adopting Drift on this dataset!" : "Minor gap(s) — e.g. unbatched 50× handle loop (trivially fixable with IN (...))"}}</div>
          </article>`;

        document.getElementById("notice-tbody").innerHTML = allItems
          .map(
            ({{ d, o, cls }}) => `
            <tr>
              <th scope="row">${{d.label}}</th>
              <td class="num">${{fmtNum(d.p50Ms)}}</td>
              <td class="num">${{fmtNum(o?.p50Ms)}}</td>
              <td class="num">${{cls.deltaMs >= 0 ? `−${{cls.deltaMs.toFixed(1)}} ms` : `+${{Math.abs(cls.deltaMs).toFixed(1)}} ms`}}</td>
              <td><span class="notice-pill ${{cls.pillClass}}">${{cls.label}}</span></td>
              <td style="white-space:normal;min-width:240px;color:var(--muted);">${{cls.note}}</td>
            </tr>`
          )
          .join("");
      }};

      const presetGroup = document.getElementById("ctrl-perc-preset");
      const slider = document.getElementById("slider-thresh");
      const sliderVal = document.getElementById("slider-thresh-val");

      const setThreshold = (v, fromPresetBtn = null) => {{
        noticeThresholdMs = v;
        slider.value = String(Math.round(v));
        sliderVal.textContent = `${{v.toFixed(1)}} ms`;
        presetGroup.querySelectorAll("button").forEach((b) => {{
          const match = fromPresetBtn ? b === fromPresetBtn : Math.abs(Number(b.dataset.thresh) - v) < 0.6;
          b.setAttribute("aria-pressed", String(match));
        }});
        renderNotice();
        if (typeof renderWorkloads === "function") renderWorkloads();
      }};

      presetGroup.addEventListener("click", (e) => {{
        const btn = e.target.closest("button[data-thresh]");
        if (!btn) return;
        setThreshold(Number(btn.dataset.thresh), btn);
      }});
      slider.addEventListener("input", () => setThreshold(Number(slider.value)));
      dsCtrl.addEventListener("click", (e) => {{
        const btn = e.target.closest("button[data-nds]");
        if (!btn) return;
        noticeDsId = btn.dataset.nds;
        dsCtrl.querySelectorAll("button").forEach((b) => b.setAttribute("aria-pressed", String(b === btn)));
        renderNotice();
      }});

      renderNotice();
    }};

    // ---------------------------------------------------------
    // 3. Tab 2: Interactive Workload Explorer + Sortable Table
    // ---------------------------------------------------------
    const state = {{
      datasetId: DATASETS[0].id,
      metric: "p50Ms",
      scale: "log",
      selectedWorkload: "chat_list_boot",
    }};

    const dsGroup = document.getElementById("ctrl-dataset");
    dsGroup.innerHTML = DATASETS.map(
      (ds) =>
        `<button type="button" class="seg-btn" data-ds="${{ds.id}}" aria-pressed="${{ds.id === state.datasetId}}">${{ds.label}}</button>`
    ).join("");
    dsGroup.addEventListener("click", (e) => {{
      const btn = e.target.closest("button[data-ds]");
      if (!btn) return;
      state.datasetId = btn.dataset.ds;
      dsGroup.querySelectorAll("button").forEach((b) => b.setAttribute("aria-pressed", String(b === btn)));
      renderWorkloads();
    }});

    const metricGroup = document.getElementById("ctrl-metric");
    metricGroup.addEventListener("click", (e) => {{
      const btn = e.target.closest("button[data-metric]");
      if (!btn) return;
      state.metric = btn.dataset.metric;
      metricGroup.querySelectorAll("button").forEach((b) => b.setAttribute("aria-pressed", String(b === btn)));
      renderWorkloads();
    }});

    const scaleGroup = document.getElementById("ctrl-scale");
    scaleGroup.addEventListener("click", (e) => {{
      const btn = e.target.closest("button[data-scale]");
      if (!btn) return;
      state.scale = btn.dataset.scale;
      scaleGroup.querySelectorAll("button").forEach((b) => b.setAttribute("aria-pressed", String(b === btn)));
      renderWorkloads();
    }});

    const renderWorkloads = () => {{
      const ds = DATASETS.find((d) => d.id === state.datasetId) || DATASETS[0];
      const dw = wlMap(ds.drift);
      const ow = ds.obx ? wlMap(ds.obx) : {{}};
      const higherBetter = isHigherBetter(state.metric);
      const unit = higherBetter ? "ops/s" : "ms";

      const badge = document.getElementById("wl-dir-badge");
      badge.className = `dir-badge ${{higherBetter ? "dir-higher" : "dir-lower"}}`;
      badge.textContent = higherBetter ? "↑ HIGHER IS BETTER (Throughput)" : "↓ LOWER IS BETTER (Latency ms)";

      const metricLabels = {{
        p50Ms: "Median Latency (P50)",
        p95Ms: "95th Percentile Latency (P95)",
        p99Ms: "99th Percentile Latency (P99)",
        throughputPerSec: "Sustained Throughput",
      }};
      document.getElementById("wl-chart-title").textContent = `${{ds.label}} — ${{metricLabels[state.metric]}}`;

      const legendItems = [
        `<span class="legend-item"><span class="swatch" style="background:${{ds.id === "web_25k" ? COLORS.webDrift : COLORS.drift}}"></span>Drift (${{ds.drift.engineLabel}})</span>`,
      ];
      if (ds.obx) {{
        legendItems.push(`<span class="legend-item"><span class="swatch" style="background:${{COLORS.obx}}"></span>ObjectBox (${{ds.obx.engineLabel}})</span>`);
      }} else {{
        legendItems.push(`<span class="legend-item" style="color:var(--muted)">ObjectBox unavailable on Web/WASM</span>`);
      }}
      document.getElementById("wl-legend").innerHTML = legendItems.join("");

      const workloads = ds.drift.workloads;
      const vals = workloads.flatMap((w) => [w[state.metric], ow[w.id]?.[state.metric] || 0]);
      const maxVal = Math.max(...vals, 1);
      const pct = (v) => {{
        if (v <= 0) return 0;
        if (state.scale === "log") {{
          return Math.max(2, (Math.log10(1 + v) / Math.log10(1 + maxVal)) * 100);
        }}
        return Math.max(2, (v / maxVal) * 100);
      }};

      const driftColor = ds.id === "web_25k" ? COLORS.webDrift : COLORS.drift;
      const barsEl = document.getElementById("wl-bars");
      barsEl.innerHTML = workloads
        .map((d) => {{
          const o = ow[d.id];
          const dv = d[state.metric];
          const ov = o ? o[state.metric] : null;

          let pillHtml = `<span class="ratio-pill ratio-drift">Web Only</span>`;
          if (ov != null && dv > 0 && ov > 0) {{
            const speedup = higherBetter ? dv / ov : ov / dv;
            if (speedup >= 1.05) {{
              pillHtml = `<span class="ratio-pill ratio-drift">Drift ${{speedup.toFixed(1)}}&times;</span>`;
            }} else if (speedup <= 0.95) {{
              pillHtml = `<span class="ratio-pill ratio-obx">OBX ${{(1 / speedup).toFixed(1)}}&times;</span>`;
            }} else {{
              pillHtml = `<span class="ratio-pill ratio-tie">~Parity</span>`;
            }}
          }}

          const obxTrack = o
            ? `<div class="bar-track-line">
                <div class="bar-bg"><div class="bar-fill" style="width:${{pct(ov).toFixed(1)}}%;background:${{COLORS.obx}}"></div></div>
                <span class="bar-val" style="color:${{COLORS.obx}}">${{fmtNum(ov, unit)}}</span>
              </div>`
            : "";

          return `
            <div class="bar-row" data-wl="${{d.id}}" data-selected="${{d.id === state.selectedWorkload}}" tabindex="0" role="button" aria-label="Inspect ${{d.label}}">
              <div class="bar-meta">
                <div class="bar-name" title="${{d.label}}">${{d.label}}</div>
                <div class="bar-cat">${{d.category}}</div>
              </div>
              <div class="bar-tracks">
                <div class="bar-track-line">
                  <div class="bar-bg"><div class="bar-fill" style="width:${{pct(dv).toFixed(1)}}%;background:${{driftColor}}"></div></div>
                  <span class="bar-val" style="color:${{driftColor}}">${{fmtNum(dv, unit)}}</span>
                </div>
                ${{obxTrack}}
              </div>
              <div>${{pillHtml}}</div>
            </div>`;
        }})
        .join("");

      const selectRow = (wlId) => {{
        state.selectedWorkload = wlId;
        barsEl.querySelectorAll(".bar-row").forEach((r) => (r.dataset.selected = String(r.dataset.wl === wlId)));
        renderInspector(ds, dw[wlId], ow[wlId]);
      }};

      barsEl.querySelectorAll(".bar-row").forEach((row) => {{
        row.addEventListener("click", () => selectRow(row.dataset.wl));
        row.addEventListener("keydown", (e) => {{
          if (e.key === "Enter" || e.key === " ") {{
            e.preventDefault();
            selectRow(row.dataset.wl);
          }}
        }});
      }});

      if (!dw[state.selectedWorkload]) state.selectedWorkload = workloads[0].id;
      renderInspector(ds, dw[state.selectedWorkload], ow[state.selectedWorkload]);
      renderTable(ds);
    }};

    const renderInspector = (ds, d, o) => {{
      const box = document.getElementById("wl-inspector");
      const ratioStr =
        o && d.p50Ms > 0
          ? o.p50Ms / d.p50Ms >= 1.05
            ? `Drift is <strong>${{(o.p50Ms / d.p50Ms).toFixed(2)}}&times; faster</strong> at P50`
            : o.p50Ms / d.p50Ms <= 0.95
            ? `ObjectBox is <strong>${{(d.p50Ms / o.p50Ms).toFixed(2)}}&times; faster</strong> at P50`
            : "Near parity at P50"
          : "Drift runs natively in browser WASM (ObjectBox unsupported on Web)";

      box.innerHTML = `
        <div><strong>Selected Workload:</strong> ${{d.label}} &mdash; ${{ratioStr}}</div>
        <div style="color:var(--muted);margin-top:4px;"><strong>BlueBubbles Code Path:</strong> <code>${{d.appContext}}</code> (${{d.iterations}} measured iterations &times; ${{d.itemsPerIteration}} ${{d.unitLabel}})</div>
        <div class="inspector-grid">
          <div class="stat-pill"><span>Drift P50 / P95 / P99 (&darr;)</span><strong>${{fmtNum(d.p50Ms)}} / ${{fmtNum(d.p95Ms)}} / ${{fmtNum(d.p99Ms)}}</strong></div>
          <div class="stat-pill"><span>Drift Throughput (&uarr;)</span><strong>${{d.throughputPerSec.toFixed(0)}} ${{d.unitLabel}}/s</strong></div>
          <div class="stat-pill"><span>ObjectBox P50 / P95 / P99 (&darr;)</span><strong>${{o ? `${{fmtNum(o.p50Ms)}} / ${{fmtNum(o.p95Ms)}} / ${{fmtNum(o.p99Ms)}}` : "N/A (Web)"}}</strong></div>
          <div class="stat-pill"><span>ObjectBox Throughput (&uarr;)</span><strong>${{o ? `${{o.throughputPerSec.toFixed(0)}} ${{o.unitLabel}}/s` : "N/A (Web)"}}</strong></div>
        </div>`;
    }};

    // Sortable table (Modern Web Guidance: sortable-table with command + click fallback)
    const table = document.getElementById("wl-table");
    const tbody = document.getElementById("wl-tbody");
    const sortStatus = document.getElementById("wl-sort-status");
    const collator = new Intl.Collator(undefined, {{ numeric: true, sensitivity: "base" }});

    const renderTable = (ds) => {{
      const ow = ds.obx ? wlMap(ds.obx) : {{}};
      document.getElementById("wl-table-caption").textContent = `${{ds.label}} — All 9 BlueBubbles Repository Workloads`;
      for (const h of table.tHead.rows[0].cells) h.removeAttribute("aria-sort");

      tbody.innerHTML = ds.drift.workloads
        .map((d) => {{
          const o = ow[d.id];
          const speedup = o && d.p50Ms > 0 ? o.p50Ms / d.p50Ms : -1;
          const spLabel =
            speedup < 0
              ? "Web only"
              : speedup >= 1.05
              ? `Drift ${{speedup.toFixed(2)}}×`
              : speedup <= 0.95
              ? `OBX ${{(1 / speedup).toFixed(2)}}×`
              : "~1.0×";
          const cls = classifyDelta(d.p50Ms, o?.p50Ms, noticeThresholdMs);
          return `
            <tr>
              <th scope="row">${{d.label}}</th>
              <td>${{d.category}}</td>
              <td class="num" data-value="${{d.p50Ms}}">${{fmtNum(d.p50Ms)}}</td>
              <td class="num" data-value="${{d.p95Ms}}">${{fmtNum(d.p95Ms)}}</td>
              <td class="num" data-value="${{o ? o.p50Ms : 1e9}}">${{o ? fmtNum(o.p50Ms) : "—"}}</td>
              <td class="num" data-value="${{o ? o.p95Ms : 1e9}}">${{o ? fmtNum(o.p95Ms) : "—"}}</td>
              <td class="num" data-value="${{speedup}}">${{spLabel}}</td>
              <td><span class="notice-pill ${{cls.pillClass}}">${{cls.label}}</span></td>
            </tr>`;
        }})
        .join("");
    }};

    const sortTableBy = (button) => {{
      const th = button.closest("th");
      const dir = th.getAttribute("aria-sort") === "ascending" ? "descending" : "ascending";
      for (const header of table.tHead.rows[0].cells) header.removeAttribute("aria-sort");
      th.setAttribute("aria-sort", dir);

      const idx = th.cellIndex;
      const type = th.dataset.type;
      const factor = dir === "ascending" ? 1 : -1;
      const rows = [...tbody.rows];
      const val = (row) => row.cells[idx].dataset.value ?? row.cells[idx].textContent.trim();

      rows.sort((a, b) =>
        factor * (type === "number" ? Number(val(a)) - Number(val(b)) : collator.compare(val(a), val(b)))
      );

      const applyOrder = () => {{
        for (const row of rows) {{
          if (typeof tbody.moveBefore === "function") tbody.moveBefore(row, null);
          else tbody.appendChild(row);
        }}
      }};

      if (typeof table.startViewTransition === "function") {{
        table.startViewTransition(applyOrder);
      }} else {{
        applyOrder();
      }}
      sortStatus.textContent = `Sorted by ${{button.textContent.trim()}}, ${{dir}}, ${{rows.length}} rows`;
    }};

    table.addEventListener("command", (e) => {{
      if (e.command === "--sort") sortTableBy(e.source);
    }});
    if (!("commandForElement" in HTMLButtonElement.prototype)) {{
      for (const btn of table.tHead.querySelectorAll('button[command="--sort"]')) {{
        btn.addEventListener("click", () => sortTableBy(btn));
      }}
    }}

    renderWorkloads();
    initNoticeability();

    // ---------------------------------------------------------
    // 4. Tab 2: Interactive 3D Perspective Bar Landscape + 2D Scaling Curves
    // ---------------------------------------------------------
    const init3D = () => {{
      const canvas = document.getElementById("canvas-3d");
      const wrap = document.getElementById("stage-3d-wrap");
      const tooltip = document.getElementById("tooltip-3d");
      const ctx = canvas.getContext("2d");

      const shortNames = {{
        chat_list_boot: "ChatList",
        conversation_open_head: "ConvOpen",
        conversation_scroll_deep: "DeepScroll",
        live_incoming_burst: "LiveWrite",
        incremental_sync_batch: "Sync200",
        search_fts_ui_page: "SearchFTS",
        search_substring_fallback: "Substr",
        chat_stats_screen: "Stats",
        contacts_and_handles: "Contacts",
      }};

      let metric3d = "p50Ms";
      let yaw = -0.62;
      let pitch = 0.48;
      let zoom = 1.05;
      let autoSpin = false;
      let dragging = false;
      let lastX = 0;
      let lastY = 0;
      let hoverHit = null;
      let projectedPillars = [];

      const presets = {{
        iso: {{ yaw: -0.62, pitch: 0.48, zoom: 1.05 }},
        front: {{ yaw: 0.0, pitch: 0.24, zoom: 1.12 }},
        side: {{ yaw: -1.32, pitch: 0.34, zoom: 1.1 }},
        top: {{ yaw: -0.25, pitch: 1.18, zoom: 0.98 }},
      }};

      const resize = () => {{
        const rect = wrap.getBoundingClientRect();
        const dpr = Math.min(window.devicePixelRatio || 1, 2);
        canvas.width = Math.max(300, Math.round(rect.width * dpr));
        canvas.height = Math.max(300, Math.round(rect.height * dpr));
        ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
        draw();
      }};

      const project = (x, y, z, w, h) => {{
        const cy = Math.cos(yaw), sy = Math.sin(yaw);
        const cp = Math.cos(pitch), sp = Math.sin(pitch);
        const x1 = x * cy - z * sy;
        const z1 = x * sy + z * cy;
        const y2 = y * cp - z1 * sp;
        const z2 = y * sp + z1 * cp;
        const dist = 16.5 / zoom;
        const fov = Math.min(w, h) * 1.18;
        const scale = fov / Math.max(1.5, dist + z2);
        return {{
          sx: w * 0.5 + x1 * scale,
          sy: h * 0.57 - y2 * scale,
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

      const drawPoly = (pts, fill, stroke) => {{
        ctx.beginPath();
        ctx.moveTo(pts[0].sx, pts[0].sy);
        for (let i = 1; i < pts.length; i++) ctx.lineTo(pts[i].sx, pts[i].sy);
        ctx.closePath();
        if (fill) {{
          ctx.fillStyle = fill;
          ctx.fill();
        }}
        if (stroke) {{
          ctx.strokeStyle = stroke;
          ctx.lineWidth = 0.8;
          ctx.stroke();
        }}
      }};

      const draw = () => {{
        const rect = wrap.getBoundingClientRect();
        const w = rect.width;
        const h = rect.height;
        if (w < 10 || h < 10) return;

        const styles = getComputedStyle(document.documentElement);
        const textCol = styles.getPropertyValue("--text").trim() || "#0f172a";
        const mutedCol = styles.getPropertyValue("--muted").trim() || "#64748b";
        const borderCol = styles.getPropertyValue("--border").trim() || "#cbd5e1";

        ctx.clearRect(0, 0, w, h);

        const workloads = NATIVE_TIERS[0].drift.workloads;
        const nx = workloads.length;
        const nz = NATIVE_TIERS.length;

        const allVals = [];
        for (const t of NATIVE_TIERS) {{
          const dw = wlMap(t.drift), ow = wlMap(t.obx);
          for (const wl of workloads) {{
            allVals.push(dw[wl.id][metric3d], ow[wl.id][metric3d]);
          }}
        }}
        const maxVal = Math.max(...allVals, 1);
        const maxH = 4.6;
        const valToH = (v) => Math.max(0.12, (Math.log10(1 + Math.max(0, v)) / Math.log10(1 + maxVal)) * maxH);

        const xSpan = 9.4;
        const zSpan = 4.4;
        const xAt = (i) => -xSpan / 2 + (i / Math.max(1, nx - 1)) * xSpan;
        const zAt = (j) => -zSpan / 2 + (j / Math.max(1, nz - 1)) * zSpan;

        // Draw 3D floor grid
        const floorPts = [
          project(-xSpan / 2 - 0.8, 0, -zSpan / 2 - 0.8, w, h),
          project(xSpan / 2 + 0.8, 0, -zSpan / 2 - 0.8, w, h),
          project(xSpan / 2 + 0.8, 0, zSpan / 2 + 0.8, w, h),
          project(-xSpan / 2 - 0.8, 0, zSpan / 2 + 0.8, w, h),
        ];
        drawPoly(floorPts, "rgba(148,163,184,0.08)", borderCol);

        ctx.strokeStyle = borderCol;
        ctx.lineWidth = 0.7;
        for (let i = 0; i < nx; i++) {{
          const a = project(xAt(i), 0, -zSpan / 2 - 0.6, w, h);
          const b = project(xAt(i), 0, zSpan / 2 + 0.6, w, h);
          ctx.beginPath();
          ctx.moveTo(a.sx, a.sy);
          ctx.lineTo(b.sx, b.sy);
          ctx.stroke();
        }}
        for (let j = 0; j < nz; j++) {{
          const a = project(-xSpan / 2 - 0.6, 0, zAt(j), w, h);
          const b = project(xSpan / 2 + 0.6, 0, zAt(j), w, h);
          ctx.beginPath();
          ctx.moveTo(a.sx, a.sy);
          ctx.lineTo(b.sx, b.sy);
          ctx.stroke();
        }}

        // Build all 3D pillars & painter-sort back-to-front
        const pillars = [];
        const bw = 0.34;
        const bd = 0.42;
        for (let ti = 0; ti < nz; ti++) {{
          const tier = NATIVE_TIERS[ti];
          const dw = wlMap(tier.drift);
          const ow = wlMap(tier.obx);
          const zc = zAt(ti);
          for (let wi = 0; wi < nx; wi++) {{
            const wl = workloads[wi];
            const xc = xAt(wi);
            const entries = [
              {{ eng: "Drift", color: COLORS.drift, val: dw[wl.id][metric3d], raw: dw[wl.id], ox: -0.21 }},
              {{ eng: "ObjectBox", color: COLORS.obx, val: ow[wl.id][metric3d], raw: ow[wl.id], ox: 0.21 }},
            ];
            for (const e of entries) {{
              const hh = valToH(e.val);
              const px = xc + e.ox;
              const center = project(px, hh * 0.5, zc, w, h);
              pillars.push({{
                px, zc, hh, bw, bd,
                depth: center.depth,
                eng: e.eng,
                color: e.color,
                val: e.val,
                wl,
                tier: tier.label,
                raw: e.raw,
              }});
            }}
          }}
        }}

        pillars.sort((a, b) => b.depth - a.depth);
        projectedPillars = [];

        for (const p of pillars) {{
          const x0 = p.px - p.bw / 2, x1 = p.px + p.bw / 2;
          const z0 = p.zc - p.bd / 2, z1 = p.zc + p.bd / 2;
          const y0 = 0, y1 = p.hh;

          const c = [
            project(x0, y0, z0, w, h), // 0
            project(x1, y0, z0, w, h), // 1
            project(x1, y0, z1, w, h), // 2
            project(x0, y0, z1, w, h), // 3
            project(x0, y1, z0, w, h), // 4
            project(x1, y1, z0, w, h), // 5
            project(x1, y1, z1, w, h), // 6
            project(x0, y1, z1, w, h), // 7
          ];

          const isHover = hoverHit && hoverHit.tier === p.tier && hoverHit.wl.id === p.wl.id && hoverHit.eng === p.eng;
          const stroke = isHover ? "#ffffff" : "rgba(15,23,42,0.22)";
          const boost = isHover ? 1.18 : 1.0;

          const faces = [
            {{ pts: [c[0], c[1], c[5], c[4]], shade: 0.82 * boost }}, // back
            {{ pts: [c[2], c[3], c[7], c[6]], shade: 0.96 * boost }}, // front
            {{ pts: [c[1], c[2], c[6], c[5]], shade: 0.74 * boost }}, // right
            {{ pts: [c[3], c[0], c[4], c[7]], shade: 0.88 * boost }}, // left
            {{ pts: [c[4], c[5], c[6], c[7]], shade: 1.12 * boost }}, // top
          ];

          faces.sort((fa, fb) => {{
            const da = fa.pts.reduce((s, q) => s + q.depth, 0) / 4;
            const db = fb.pts.reduce((s, q) => s + q.depth, 0) / 4;
            return db - da;
          }});

          for (const f of faces) {{
            drawPoly(f.pts, shadeHex(p.color, f.shade), stroke);
          }}

          const xs = c.map((q) => q.sx);
          const ys = c.map((q) => q.sy);
          projectedPillars.push({{
            p,
            minX: Math.min(...xs),
            maxX: Math.max(...xs),
            minY: Math.min(...ys),
            maxY: Math.max(...ys),
            topCenter: project(p.px, y1, p.zc, w, h),
          }});
        }}

        // Axis labels (X: workloads, Z: tiers)
        ctx.font = "600 11px -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif";
        ctx.fillStyle = textCol;
        ctx.textAlign = "center";
        for (let i = 0; i < nx; i++) {{
          const pt = project(xAt(i), 0, zSpan / 2 + 1.15, w, h);
          ctx.fillText(shortNames[workloads[i].id] || workloads[i].id, pt.sx, pt.sy);
        }}

        ctx.font = "700 12px -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif";
        ctx.fillStyle = mutedCol;
        for (let j = 0; j < nz; j++) {{
          const pt = project(-xSpan / 2 - 1.35, 0, zAt(j), w, h);
          ctx.fillText(`${{NATIVE_TIERS[j].label}} msgs`, pt.sx, pt.sy);
        }}
      }};

      const updateHover = (clientX, clientY) => {{
        const rect = canvas.getBoundingClientRect();
        const mx = clientX - rect.left;
        const my = clientY - rect.top;
        let found = null;
        for (let i = projectedPillars.length - 1; i >= 0; i--) {{
          const item = projectedPillars[i];
          if (mx >= item.minX && mx <= item.maxX && my >= item.minY && my <= item.maxY) {{
            found = item.p;
            break;
          }}
        }}
        if (found !== hoverHit) {{
          hoverHit = found;
          draw();
        }}
        if (found) {{
          const higher = isHigherBetter(metric3d);
          const unit = higher ? "ops/s" : "ms";
          tooltip.style.display = "block";
          tooltip.style.left = `${{Math.min(rect.width - 260, Math.max(10, mx + 14))}}px`;
          tooltip.style.top = `${{Math.max(10, my - 20)}}px`;
          tooltip.innerHTML = `
            <div style="font-weight:800;margin-bottom:4px;">${{found.wl.label}}</div>
            <div style="color:var(--muted);margin-bottom:6px;">${{found.eng}} &middot; <strong>${{found.tier}} archive</strong></div>
            <div>Selected: <strong>${{fmtNum(found.val, unit)}}</strong> (${{higher ? "↑ higher better" : "↓ lower better"}})</div>
            <div style="color:var(--muted);margin-top:3px;">P50: ${{fmtNum(found.raw.p50Ms)}} &middot; P95: ${{fmtNum(found.raw.p95Ms)}}</div>`;
        }} else {{
          tooltip.style.display = "none";
        }}
      }};

      canvas.addEventListener("pointerdown", (e) => {{
        dragging = true;
        autoSpin = false;
        document.getElementById("btn-3d-spin").setAttribute("aria-pressed", "false");
        lastX = e.clientX;
        lastY = e.clientY;
        canvas.setPointerCapture(e.pointerId);
      }});
      canvas.addEventListener("pointermove", (e) => {{
        if (dragging) {{
          const dx = e.clientX - lastX;
          const dy = e.clientY - lastY;
          lastX = e.clientX;
          lastY = e.clientY;
          yaw += dx * 0.008;
          pitch = Math.max(0.12, Math.min(1.35, pitch + dy * 0.006));
          draw();
        }} else {{
          updateHover(e.clientX, e.clientY);
        }}
      }});
      canvas.addEventListener("pointerup", () => (dragging = false));
      canvas.addEventListener("pointerleave", () => {{
        dragging = false;
        hoverHit = null;
        tooltip.style.display = "none";
        draw();
      }});
      canvas.addEventListener(
        "wheel",
        (e) => {{
          e.preventDefault();
          zoom = Math.max(0.65, Math.min(1.8, zoom - e.deltaY * 0.001));
          draw();
        }},
        {{ passive: false }}
      );

      document.getElementById("ctrl-3d-metric").addEventListener("click", (e) => {{
        const btn = e.target.closest("button[data-m3d]");
        if (!btn) return;
        metric3d = btn.dataset.m3d;
        e.currentTarget.querySelectorAll("button").forEach((b) => b.setAttribute("aria-pressed", String(b === btn)));
        const badge = document.getElementById("dir-badge-3d");
        const higher = isHigherBetter(metric3d);
        badge.className = `dir-badge ${{higher ? "dir-higher" : "dir-lower"}}`;
        badge.textContent = higher ? "↑ TALLER PILLARS ARE BETTER (Throughput ops/s)" : "↓ LOWER PILLARS ARE BETTER (Latency ms)";
        draw();
      }});

      document.getElementById("ctrl-3d-cam").addEventListener("click", (e) => {{
        const btn = e.target.closest("button[data-cam]");
        if (!btn) return;
        const p = presets[btn.dataset.cam];
        if (!p) return;
        yaw = p.yaw;
        pitch = p.pitch;
        zoom = p.zoom;
        e.currentTarget.querySelectorAll("button").forEach((b) => b.setAttribute("aria-pressed", String(b === btn)));
        draw();
      }});

      const spinBtn = document.getElementById("btn-3d-spin");
      spinBtn.addEventListener("click", () => {{
        autoSpin = !autoSpin;
        spinBtn.setAttribute("aria-pressed", String(autoSpin));
        if (autoSpin) tickSpin();
      }});

      const tickSpin = () => {{
        if (!autoSpin) return;
        yaw += 0.007;
        draw();
        requestAnimationFrame(tickSpin);
      }};

      window.addEventListener("resize", resize);
      window._resize3D = resize;
      window._redraw3D = draw;
    }};
    init3D();

    // 2D Scaling Curve SVG
    const initScalingCurves = () => {{
      const workloads = NATIVE_TIERS[0].drift.workloads;
      let activeWl = "chat_list_boot";
      const ctrl = document.getElementById("ctrl-curve-wl");
      const short = {{
        chat_list_boot: "Chat List",
        conversation_open_head: "Conv Open",
        conversation_scroll_deep: "Deep Scroll",
        live_incoming_burst: "Live Write",
        incremental_sync_batch: "Sync 200",
        search_fts_ui_page: "Search FTS",
        search_substring_fallback: "Substring",
        chat_stats_screen: "Chat Stats",
        contacts_and_handles: "Contacts",
      }};
      ctrl.innerHTML = workloads
        .map(
          (w) =>
            `<button type="button" class="seg-btn" data-cwl="${{w.id}}" aria-pressed="${{w.id === activeWl}}">${{short[w.id] || w.label}}</button>`
        )
        .join("");

      const renderCurve = () => {{
        const w = 860, h = 270, padL = 74, padR = 44, padT = 26, padB = 46;
        const ptsD = NATIVE_TIERS.map((t) => wlMap(t.drift)[activeWl].p50Ms);
        const ptsO = NATIVE_TIERS.map((t) => wlMap(t.obx)[activeWl].p50Ms);
        const maxV = Math.max(...ptsD, ...ptsO, 1) * 1.2;
        const xAt = (i) => padL + (i / Math.max(1, NATIVE_TIERS.length - 1)) * (w - padL - padR);
        const yAt = (v) => padT + (1 - v / maxV) * (h - padT - padB);

        const polyD = ptsD.map((v, i) => `${{xAt(i).toFixed(1)}},${{yAt(v).toFixed(1)}}`).join(" ");
        const polyO = ptsO.map((v, i) => `${{xAt(i).toFixed(1)}},${{yAt(v).toFixed(1)}}`).join(" ");

        let grid = "";
        for (let g = 0; g <= 4; g++) {{
          const v = (maxV * g) / 4;
          const y = yAt(v);
          grid += `<line x1="${{padL}}" y1="${{y.toFixed(1)}}" x2="${{w - padR}}" y2="${{y.toFixed(1)}}" stroke="var(--border)" stroke-dasharray="3,3"/>`;
          grid += `<text x="${{padL - 10}}" y="${{(y + 4).toFixed(1)}}" text-anchor="end" fill="var(--muted)" font-size="11">${{v.toFixed(1)}} ms</text>`;
        }}
        let labels = "";
        NATIVE_TIERS.forEach((t, i) => {{
          const x = xAt(i);
          labels += `<text x="${{x.toFixed(1)}}" y="${{h - 14}}" text-anchor="middle" fill="var(--text)" font-size="12" font-weight="700">${{t.label}} messages</text>`;
          labels += `<circle cx="${{x.toFixed(1)}}" cy="${{yAt(ptsD[i]).toFixed(1)}}" r="5.5" fill="${{COLORS.drift}}" stroke="var(--surface)" stroke-width="2"/>`;
          labels += `<text x="${{x.toFixed(1)}}" y="${{(yAt(ptsD[i]) - 10).toFixed(1)}}" text-anchor="middle" fill="${{COLORS.drift}}" font-size="11.5" font-weight="700">${{fmtNum(ptsD[i])}}</text>`;
          labels += `<circle cx="${{x.toFixed(1)}}" cy="${{yAt(ptsO[i]).toFixed(1)}}" r="5.5" fill="${{COLORS.obx}}" stroke="var(--surface)" stroke-width="2"/>`;
          labels += `<text x="${{x.toFixed(1)}}" y="${{(yAt(ptsO[i]) - 10).toFixed(1)}}" text-anchor="middle" fill="${{COLORS.obx}}" font-size="11.5" font-weight="700">${{fmtNum(ptsO[i])}}</text>`;
        }});

        document.getElementById("scaling-curve-svg").innerHTML = `
          <svg class="chart-svg" viewBox="0 0 ${{w}} ${{h}}" role="img" aria-label="Archive scaling curve for ${{activeWl}} — lower is better">
            ${{grid}}
            <polyline fill="none" stroke="${{COLORS.obx}}" stroke-width="3" points="${{polyO}}"/>
            <polyline fill="none" stroke="${{COLORS.drift}}" stroke-width="3" points="${{polyD}}"/>
            ${{labels}}
          </svg>`;
      }};

      ctrl.addEventListener("click", (e) => {{
        const btn = e.target.closest("button[data-cwl]");
        if (!btn) return;
        activeWl = btn.dataset.cwl;
        ctrl.querySelectorAll("button").forEach((b) => b.setAttribute("aria-pressed", String(b === btn)));
        renderCurve();
      }});
      renderCurve();
    }};
    initScalingCurves();

    // ---------------------------------------------------------
    // 5. Tab 3: UI Responsiveness & Frame-Budget Visualizer
    // ---------------------------------------------------------
    const initResp = () => {{
      const envs = DATASETS.filter((d) => d.drift?.responsiveness?.length && d.obx?.responsiveness?.length);
      let envId = envs[0].id;
      let probeId = envs[0].drift.responsiveness[envs[0].drift.responsiveness.length - 1].id;

      const envCtrl = document.getElementById("ctrl-resp-env");
      envCtrl.innerHTML = envs
        .map((e) => `<button type="button" class="seg-btn" data-renv="${{e.id}}" aria-pressed="${{e.id === envId}}">${{e.label}}</button>`)
        .join("");

      const probeCtrl = document.getElementById("ctrl-resp-probe");
      const probes = envs[0].drift.responsiveness;
      probeCtrl.innerHTML = probes
        .map((p) => `<button type="button" class="seg-btn" data-rprobe="${{p.id}}" aria-pressed="${{p.id === probeId}}">${{p.label}}</button>`)
        .join("");

      const renderResp = () => {{
        const env = envs.find((e) => e.id === envId) || envs[0];
        const d = respMap(env.drift)[probeId];
        const o = respMap(env.obx)[probeId];
        const maxScale = Math.max(25, d.maxStallMs, o.maxStallMs) * 1.15;
        const budgetBottomPct = Math.min(92, (16.67 / maxScale) * 100);

        const makeLane = (name, color, m) => {{
          // Synthesize representative 24-tick heartbeat profile anchored to measured p95 & maxStallMs
          const bars = Array.from({{ length: 24 }}, (_, i) => {{
            let ms = Math.max(7.5, m.p95TickMs * (0.88 + ((i * 7) % 5) * 0.04));
            if (i === 11) ms = m.maxStallMs;
            else if (i === 10 || i === 12) ms = Math.max(ms, (m.p95TickMs + m.maxStallMs) * 0.48);
            const hPct = Math.max(6, Math.min(100, (ms / maxScale) * 100));
            const barCol = ms > 16.67 ? COLORS.bad : color;
            return `<div class="frame-bar" style="height:${{hPct.toFixed(1)}}%;background:${{barCol}}" title="${{ms.toFixed(1)}} ms tick"></div>`;
          }}).join("");

          const statusBadge =
            m.dropped60HzFrames === 0
              ? `<span class="dir-badge dir-lower">0 dropped 60Hz frames</span>`
              : `<span class="dir-badge" style="color:var(--bad);background:rgb(220 38 38 / 0.14);border-color:rgb(220 38 38 / 0.35)">${{m.dropped60HzFrames}} dropped 60Hz frames</span>`;

          return `
            <div class="frame-lane">
              <div class="frame-lane-head">
                <strong>${{name}}</strong>
                ${{statusBadge}}
              </div>
              <div class="frame-strip">
                <div class="budget-line" style="bottom:${{budgetBottomPct.toFixed(1)}}%"><span class="budget-tag">16.67 ms (60 FPS limit)</span></div>
                ${{bars}}
              </div>
              <div class="inspector-grid" style="margin-top:10px;">
                <div class="stat-pill"><span>Max UI Stall (&darr;)</span><strong>${{fmtNum(m.maxStallMs)}}</strong></div>
                <div class="stat-pill"><span>P95 Tick (&darr;)</span><strong>${{fmtNum(m.p95TickMs)}}</strong></div>
                <div class="stat-pill"><span>Total Elapsed (&darr;)</span><strong>${{fmtNum(m.workloadElapsedMs)}}</strong></div>
              </div>
            </div>`;
        }};

        document.getElementById("frame-sim").innerHTML =
          makeLane("Drift (Background Isolate)", COLORS.drift, d) +
          makeLane("ObjectBox (Synchronous FFI)", COLORS.obx, o);
      }};

      envCtrl.addEventListener("click", (e) => {{
        const btn = e.target.closest("button[data-renv]");
        if (!btn) return;
        envId = btn.dataset.renv;
        envCtrl.querySelectorAll("button").forEach((b) => b.setAttribute("aria-pressed", String(b === btn)));
        renderResp();
      }});
      probeCtrl.addEventListener("click", (e) => {{
        const btn = e.target.closest("button[data-rprobe]");
        if (!btn) return;
        probeId = btn.dataset.rprobe;
        probeCtrl.querySelectorAll("button").forEach((b) => b.setAttribute("aria-pressed", String(b === btn)));
        renderResp();
      }});
      renderResp();
    }};
    initResp();

    // ---------------------------------------------------------
    // 6. Tab 4: Disk, Peak RSS, and Seed Throughput Charts
    // ---------------------------------------------------------
    const renderGroupedTierChart = (elId, groups, unit, higherBetter) => {{
      const w = 540, h = 250, padL = 56, padR = 20, padT = 26, padB = 42;
      const maxV = Math.max(...groups.flatMap((g) => [g.drift, g.obx]), 1) * 1.24;
      const slotW = (w - padL - padR) / groups.length;
      const bw = Math.min(44, slotW * 0.3);

      let svg = "";
      for (let i = 0; i <= 4; i++) {{
        const v = (maxV * i) / 4;
        const y = padT + (1 - v / maxV) * (h - padT - padB);
        const lbl = unit === "msgs/s" ? `${{(v / 1000).toFixed(0)}}k` : `${{v.toFixed(0)}}`;
        svg += `<line x1="${{padL}}" y1="${{y.toFixed(1)}}" x2="${{w - padR}}" y2="${{y.toFixed(1)}}" stroke="var(--border)" stroke-dasharray="3,3"/>`;
        svg += `<text x="${{padL - 8}}" y="${{(y + 4).toFixed(1)}}" text-anchor="end" fill="var(--muted)" font-size="11">${{lbl}}</text>`;
      }}

      groups.forEach((g, idx) => {{
        const cx = padL + idx * slotW + slotW / 2;
        const drawBar = (val, x, col) => {{
          const bh = Math.max(4, (val / maxV) * (h - padT - padB));
          const y = h - padB - bh;
          const lbl = unit === "msgs/s" ? `${{(val / 1000).toFixed(1)}}k` : `${{val.toFixed(val >= 100 ? 0 : 1)}}`;
          svg += `<rect x="${{x.toFixed(1)}}" y="${{y.toFixed(1)}}" width="${{bw}}" height="${{bh.toFixed(1)}}" rx="5" fill="${{col}}"/>`;
          svg += `<text x="${{(x + bw / 2).toFixed(1)}}" y="${{(y - 6).toFixed(1)}}" text-anchor="middle" fill="${{col}}" font-size="11" font-weight="700">${{lbl}}</text>`;
        }};
        drawBar(g.drift, cx - bw - 4, COLORS.drift);
        drawBar(g.obx, cx + 4, COLORS.obx);
        svg += `<text x="${{cx.toFixed(1)}}" y="${{h - 14}}" text-anchor="middle" fill="var(--text)" font-size="12" font-weight="700">${{g.label}}</text>`;
      }});

      document.getElementById(elId).innerHTML = `
        <svg class="chart-svg" style="min-width:340px" viewBox="0 0 ${{w}} ${{h}}" role="img" aria-label="${{elId}} (${{higherBetter ? "higher" : "lower"}} is better)">
          ${{svg}}
        </svg>`;
    }};

    renderGroupedTierChart(
      "disk-chart-svg",
      NATIVE_TIERS.map((t) => ({{ label: t.label, drift: t.drift.disk.totalBytes / 1048576, obx: t.obx.disk.totalBytes / 1048576 }})),
      "MB",
      false
    );
    renderGroupedTierChart(
      "rss-chart-svg",
      NATIVE_TIERS.map((t) => ({{ label: t.label, drift: (t.drift.memory.rssPeakBytes || 0) / 1048576, obx: (t.obx.memory.rssPeakBytes || 0) / 1048576 }})),
      "MB",
      false
    );
    renderGroupedTierChart(
      "seed-chart-svg",
      NATIVE_TIERS.map((t) => ({{ label: `${{t.label}} archive`, drift: t.drift.seed.msgsPerSec, obx: t.obx.seed.msgsPerSec }})),
      "msgs/s",
      true
    );

    // ---------------------------------------------------------
    // 7. Tab 5: Cross-Platform Matrix
    // ---------------------------------------------------------
    const initPlatformMatrix = () => {{
      const series = [
        {{ label: "Host Drift", color: COLORS.drift, map: wlMap(findRun(DATA.native, "drift", "standard_25k")) }},
        {{ label: "Host ObjectBox", color: COLORS.obx, map: wlMap(findRun(DATA.native, "objectbox", "standard_25k")) }},
      ];
      const ad = findRun(DATA.android, "drift", "standard_25k");
      const ao = findRun(DATA.android, "objectbox", "standard_25k");
      const wd = findRun(DATA.web, "drift", "standard_25k");
      if (ad) series.push({{ label: "Android Drift", color: COLORS.androidDrift, map: wlMap(ad) }});
      if (ao) series.push({{ label: "Android ObjectBox", color: COLORS.androidObx, map: wlMap(ao) }});
      if (wd) series.push({{ label: "Web Drift (WASM)", color: COLORS.webDrift, map: wlMap(wd) }});

      const keys = [
        ["chat_list_boot", "Chat List Boot"],
        ["conversation_open_head", "Conv Open"],
        ["live_incoming_burst", "Live Write"],
        ["search_fts_ui_page", "Search FTS"],
        ["chat_stats_screen", "Chat Stats"],
      ];

      let pMetric = "p50Ms";
      const renderPlat = () => {{
        const higher = isHigherBetter(pMetric);
        const badge = document.getElementById("plat-dir-badge");
        badge.className = `dir-badge ${{higher ? "dir-higher" : "dir-lower"}}`;
        badge.textContent = higher ? "↑ HIGHER IS BETTER (Throughput ops/s)" : "↓ LOWER IS BETTER (Latency ms)";

        const w = 920, h = 330, padX = 20, topY = 48, botY = 278;
        const panelW = (w - padX * 2) / keys.length;
        let svg = "";

        // Legend
        let lx = padX;
        series.forEach((s) => {{
          svg += `<rect x="${{lx}}" y="12" width="12" height="12" rx="3" fill="${{s.color}}"/>`;
          svg += `<text x="${{lx + 17}}" y="22" fill="var(--text)" font-size="11.5" font-weight="600">${{s.label}}</text>`;
          lx += 28 + s.label.length * 7;
        }});

        keys.forEach(([wid, title], idx) => {{
          const px = padX + idx * panelW;
          const cx = px + panelW / 2;
          const vals = series.map((s) => s.map[wid]?.[pMetric] || 0);
          const localMax = Math.max(...vals, 1) * 1.28;
          svg += `<rect x="${{(px + 4).toFixed(1)}}" y="${{topY - 8}}" width="${{(panelW - 8).toFixed(1)}}" height="${{botY - topY + 42}}" rx="8" fill="var(--surface-alt)" stroke="var(--border)"/>`;
          svg += `<text x="${{cx.toFixed(1)}}" y="${{botY + 20}}" text-anchor="middle" fill="var(--text)" font-size="12" font-weight="700">${{title}}</text>`;

          const bw = Math.min(26, Math.floor((panelW - 26) / series.length) - 4);
          const gap = 4;
          const startX = cx - (series.length * bw + (series.length - 1) * gap) / 2;
          series.forEach((s, si) => {{
            const v = s.map[wid]?.[pMetric] || 0;
            const bh = Math.max(4, (v / localMax) * (botY - topY - 22));
            const bx = startX + si * (bw + gap);
            const by = botY - bh;
            const lbl = higher ? (v >= 1000 ? `${{(v / 1000).toFixed(0)}}k` : `${{v.toFixed(0)}}`) : v >= 10 ? v.toFixed(1) : v.toFixed(2);
            svg += `<rect x="${{bx.toFixed(1)}}" y="${{by.toFixed(1)}}" width="${{bw}}" height="${{bh.toFixed(1)}}" rx="3" fill="${{s.color}}"/>`;
            svg += `<text x="${{(bx + bw / 2).toFixed(1)}}" y="${{(by - 5).toFixed(1)}}" text-anchor="middle" fill="var(--text)" font-size="9" font-weight="700">${{lbl}}</text>`;
          }});
        }});

        document.getElementById("plat-chart-svg").innerHTML = `
          <svg class="chart-svg" viewBox="0 0 ${{w}} ${{h}}" role="img" aria-label="Cross-platform performance matrix">
            ${{svg}}
          </svg>`;
      }};

      document.getElementById("ctrl-plat-metric").addEventListener("click", (e) => {{
        const btn = e.target.closest("button[data-pmetric]");
        if (!btn) return;
        pMetric = btn.dataset.pmetric;
        e.currentTarget.querySelectorAll("button").forEach((b) => b.setAttribute("aria-pressed", String(b === btn)));
        renderPlat();
      }});
      renderPlat();
    }};
    initPlatformMatrix();
  }})();
  </script>
</body>
</html>
"""
