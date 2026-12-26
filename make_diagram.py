#!/usr/bin/env python3
"""Generate the README architecture diagram, one SVG per colour scheme.

Two files rather than one self-switching file: GitHub strips <style> blocks
from inline SVG, so a `prefers-color-scheme` media query inside the document is
silently dropped. The README pairs them with <picture>, which GitHub honours.

A README diagram is studied, not narrated, so it is COMPLETE rather than
minimal.
Run:  python3 make_diagram.py
"""

import os

HERE = os.path.dirname(os.path.abspath(__file__))

# ------------------------------------------------------------------------------
# Geometry and style (shared with the other projects' diagrams)
# ------------------------------------------------------------------------------
NW, NH = 420, 110                          # node width, height
GUTTER = 140                               # between columns: room for a label
MARGIN = 40
COL = [MARGIN + i * (NW + GUTTER) for i in range(3)]
ROW = [40 + i * 200 for i in range(4)]
W = MARGIN * 2 + NW * 3 + GUTTER * 2
H = ROW[-1] + NH + 40 + 0
TITLE_PX, SUB_PX, EDGE_PX = 26, 17, 16

THEMES = {
    "dark": {
        "bg": "#0d1117", "panel": "#161b22", "text": "#e6edf3",
        "muted": "#8b949e", "line": "#58a6ff", "local": "#39c5bb",
        "purple": "#c39be8", "navy": "#c8d6e8", "blue": "#58a6ff",
        "amber": "#f2c163", "store": "#7ee787",
    },
    "light": {
        "bg": "#ffffff", "panel": "#f6f8fa", "text": "#1f2328",
        "muted": "#59636e", "line": "#0969da", "local": "#137e77",
        "purple": "#8250df", "navy": "#475467", "blue": "#0969da",
        "amber": "#9a6700", "store": "#1a7f37",
    },
}

# Lucide icon paths, on a 24-unit grid.
ICONS = {
    "globe": ['<circle cx="12" cy="12" r="10"/>',
              '<path d="M12 2a14.5 14.5 0 0 0 0 20 14.5 14.5 0 0 0 0-20"/>',
              '<path d="M2 12h20"/>'],
    "route": ['<circle cx="6" cy="19" r="3"/>', '<circle cx="18" cy="5" r="3"/>',
              '<path d="M12 19h4.5a3.5 3.5 0 0 0 0-7h-8a3.5 3.5 0 0 1 0-7H12"/>'],
    "network": ['<rect x="16" y="16" width="6" height="6" rx="1"/>',
                '<rect x="2" y="16" width="6" height="6" rx="1"/>',
                '<rect x="9" y="2" width="6" height="6" rx="1"/>',
                '<path d="M5 16v-3a1 1 0 0 1 1-1h12a1 1 0 0 1 1 1v3"/>',
                '<path d="M12 12V8"/>'],
    "layers": ['<path d="m12.83 2.18a2 2 0 0 0-1.66 0L2.6 6.08a1 1 0 0 0 0 1.83'
               'l8.58 3.91a2 2 0 0 0 1.66 0l8.58-3.9a1 1 0 0 0 0-1.83Z"/>',
               '<path d="m22 17.65-9.17 4.16a2 2 0 0 1-1.66 0L2 17.65"/>',
               '<path d="m22 12.65-9.17 4.16a2 2 0 0 1-1.66 0L2 12.65"/>'],
    "database": ['<ellipse cx="12" cy="5" rx="9" ry="3"/>',
                 '<path d="M3 5V19A9 3 0 0 0 21 19V5"/>',
                 '<path d="M3 12A9 3 0 0 0 21 12"/>'],
    "key": ['<path d="M2.586 17.414A2 2 0 0 0 2 18.828V21a1 1 0 0 0 1 1h3a1 1 0 0 0 '
            '1-1v-1a1 1 0 0 1 1-1h1a1 1 0 0 0 1-1v-1a1 1 0 0 1 1-1h.172a2 2 0 0 0 '
            '1.414-.586l.814-.814a6.5 6.5 0 1 0-4-4z"/>',
            '<circle cx="16.5" cy="7.5" r=".5"/>'],
    "monitor": ['<rect width="20" height="14" x="2" y="3" rx="2"/>',
                '<line x1="8" x2="16" y1="21" y2="21"/>',
                '<line x1="12" x2="12" y1="17" y2="21"/>'],
    "terminal": ['<polyline points="4 17 10 11 4 5"/>',
                 '<line x1="12" x2="20" y1="19" y2="19"/>'],
    "users": ['<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/>',
              '<circle cx="9" cy="7" r="4"/>',
              '<path d="M22 21v-2a4 4 0 0 0-3-3.87"/>',
              '<path d="M16 3.13a4 4 0 0 1 0 7.75"/>'],
    "file": ['<path d="M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7Z"/>',
             '<path d="M14 2v4a2 2 0 0 0 2 2h4"/>', '<path d="M10 9H8"/>',
             '<path d="M16 13H8"/>', '<path d="M16 17H8"/>'],
}

NODES = {}


def _r(nid):
    """Return (left, top, right, bottom, centre-x, centre-y) for a node."""
    x, y = NODES[nid][0], NODES[nid][1]
    return x, y, x + NW, y + NH, x + NW / 2, y + NH / 2


def gutter_x(c):
    """Centre of the gutter to the right of column c."""
    return COL[c] + NW + GUTTER / 2


def gutter_y(r):
    """Centre of the gap below row r."""
    return ROW[r] + NH + (ROW[1] - ROW[0] - NH) / 2


# ------------------------------------------------------------------------------
# Layout
# ------------------------------------------------------------------------------
# Way 1 is the top row, straight across. Way 2 is the second row and joins it
# at DataSync. What the two ways need to work sits below.
#
# id: (x, y, colour key, icon, title, subtitle[, "dashed"])
NODES.update({
    "efs":      (COL[0], ROW[0], "blue", "database", "Amazon EFS",
                 "the one copy of the data, /projects"),
    "ds":       (COL[1], ROW[0], "navy", "route", "AWS DataSync",
                 "one task per way, hourly schedule off"),
    "s3":       (COL[2], ROW[0], "store", "database", "S3 bucket, versioned",
                 "efs/  smb/  reports/"),
    "gw":       (COL[0], ROW[1], "amber", "terminal", "Samba gateway",
                 "Ubuntu 24.04, share [projects]"),
    "agent":    (COL[1], ROW[1], "amber", "layers", "DataSync agent",
                 "t3.2xlarge, AWS's own image"),
    "cw":       (COL[2], ROW[1], "store", "file", "CloudWatch Logs",
                 "/datasync/lab, 7 days"),
    "dc":       (COL[0], ROW[2], "purple", "users", "mini-AD DC",
                 "Samba, mcloud.mikecloud.com"),
    "secrets":  (COL[1], ROW[2], "store", "key", "Secrets Manager",
                 "datasync/admin, jsmith, svc-datasync"),
    "tf":       (COL[2], ROW[2], "navy", "terminal", "apply.sh (Terraform)",
                 "builds all, activates the agent"),
    "nat":      (COL[0], ROW[3], "navy", "network", "NAT Gateway",
                 "outbound for the private subnet"),
    "flag":     (COL[1], ROW[3], "store", "file", "SSM parameter",
                 "/datasync/efs-ready"),
})

efs, ds, s3, gw, ag, cw = (_r(k) for k in ("efs", "ds", "s3", "gw", "agent", "cw"))
dc, sec, tf, nat, flag = (_r(k) for k in ("dc", "secrets", "tf", "nat", "flag"))

# id: (path, colour key, label, label_x, label_y, anchor[, "dashed"])
EDGES = {
    "e_way1":  (f"M{efs[2]},{efs[5]} H{ds[0] - 5}", "blue",
                "1: NFS, no agent", gutter_x(0), efs[5] - 12, "middle"),
    "e_s3":    (f"M{ds[2]},{ds[5]} H{s3[0] - 5}", "store",
                "IAM role", gutter_x(1), ds[5] - 12, "middle"),
    "e_nfs":   (f"M{gw[4]},{gw[1]} V{efs[3] + 5}", "store",
                "NFS mount", gw[4] + 14, gutter_y(0) + 6, "start"),
    "e_smb":   (f"M{gw[2]},{gw[5]} H{ag[0] - 5}", "amber",
                "2: SMB :445", gutter_x(0), gw[5] - 12, "middle"),
    "e_https": (f"M{ag[4]},{ag[1]} V{ds[3] + 5}", "amber",
                "2: HTTPS :443", ag[4] + 14, gutter_y(0) + 6, "start"),
    "e_logs":  (f"M{ds[2]},{ds[5] + 30} H{gutter_x(1)} V{cw[5] - 20} H{cw[0] - 5}", "store",
                "logs", gutter_x(1) + 8, gutter_y(0) + 6, "start"),
    "e_act":   (f"M{tf[0]},{tf[5] - 20} H{gutter_x(1)} V{ag[5] + 20} H{ag[2] + 5}", "line",
                "key :80", gutter_x(1) + 8, gutter_y(1) + 6, "start"),
    "e_pw":    (f"M{tf[0]},{tf[5] + 20} H{sec[2] + 5}", "store",
                "SMB login", gutter_x(1), tf[5] + 44, "middle"),
    "e_sec":   (f"M{gw[2]},{gw[5] + 30} H{gutter_x(0)} V{sec[5]} H{sec[0] - 5}", "store",
                "join login", gutter_x(0) - 8, gutter_y(1) + 6, "end"),
    "e_join":  (f"M{gw[4]},{gw[3]} V{dc[1] - 5}", "purple",
                "join", gw[4] + 14, gutter_y(1) + 6, "start"),
    "e_nat":   (f"M{dc[4]},{dc[3]} V{nat[1] - 5}", "navy",
                "outbound", dc[4] + 14, gutter_y(2) + 6, "start"),
    "e_flag":  (f"M{gw[0]},{gw[5]} H{gw[0] - 22} V{gutter_y(2) - 12} H{gutter_x(0)} "
                f"V{flag[5]} H{flag[0] - 5}", "store",
                "ready", gutter_x(0) + 8, flag[5] - 12, "start"),
}

ALT = ("One set of files on Amazon EFS is copied to one S3 bucket in two ways. Way 1: "
       "AWS DataSync mounts EFS itself over NFS, with no agent. Way 2: a Samba gateway "
       "mounts the same EFS and shares it over SMB; a DataSync agent on EC2 mounts that "
       "share and sends the data to DataSync over HTTPS. DataSync assumes an IAM role to "
       "write to the prefixes efs, smb and reports in the versioned bucket, and logs to "
       "CloudWatch. The gateway joins a Samba mini-AD domain, reads its join password "
       "from Secrets Manager, and sets an SSM parameter when the data is ready. apply.sh "
       "runs Terraform, which activates the agent over port 80 and gives the SMB "
       "location its login. A NAT gateway gives the private subnet outbound access.")

# ------------------------------------------------------------------------------
# Rendering
# ------------------------------------------------------------------------------
from html import escape

FONT = "-apple-system, BlinkMacSystemFont, Segoe UI, Helvetica, Arial, sans-serif"


def node_svg(nid, t):
    """Render one service box: rounded panel, icon, title, subtitle."""
    x, y, key, icon, title, sub, *opt = NODES[nid]
    title, sub = escape(title), escape(sub)
    colour = t[key]
    dash = ' stroke-dasharray="10 7"' if opt and opt[0] == "dashed" else ""
    scale = 1.25
    isz = 24 * scale
    ix, iy = x + 20, y + (NH - isz) / 2
    tx = x + 20 + isz + 14
    return "".join([
        f'<rect x="{x}" y="{y}" width="{NW}" height="{NH}" rx="10" ry="10" '
        f'fill="{t["panel"]}" stroke="{colour}" stroke-width="2"{dash}/>',
        f'<g transform="translate({ix},{iy}) scale({scale})" fill="none" '
        f'stroke="{colour}" stroke-width="2" stroke-linecap="round" '
        f'stroke-linejoin="round">' + "".join(ICONS[icon]) + "</g>",
        f'<text x="{tx}" y="{y + NH/2 - 4}" font-family="{FONT}" '
        f'font-size="{TITLE_PX}" font-weight="600" fill="{t["text"]}">{title}</text>',
        f'<text x="{tx}" y="{y + NH/2 + 22}" font-family="{FONT}" '
        f'font-size="{SUB_PX}" fill="{t["muted"]}">{sub}</text>',
    ])


def edge_svg(eid, t):
    """Render one arrow plus its label (on a background chip, so lines that
    pass behind a label never cut through its text)."""
    d, key, label, lx, ly, anchor, *opt = EDGES[eid]
    label = escape(label)
    colour = t[key]
    dash = ' stroke-dasharray="8 6"' if opt and opt[0] == "dashed" else ""
    out = (f'<path d="{d}" fill="none" stroke="{colour}" stroke-width="2"{dash} '
           f'marker-end="url(#a_{eid})"/>')
    if label:
        out += (f'<text x="{lx}" y="{ly}" text-anchor="{anchor}" '
                f'font-family="{FONT}" font-size="{EDGE_PX}" font-weight="600" '
                f'fill="{colour}" stroke="{t["bg"]}" stroke-width="6" '
                f'paint-order="stroke">{label}</text>')
    return out


def build(t):
    """Assemble the diagram for one theme."""
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" '
           f'viewBox="0 0 {W} {H}" role="img" aria-label="{ALT}">', "<defs>"]
    # One marker per edge: a shared marker cannot carry per-edge colour.
    for eid, spec in EDGES.items():
        out.append(
            f'<marker id="a_{eid}" viewBox="0 0 10 10" refX="9" refY="5" '
            f'markerWidth="5" markerHeight="5" orient="auto-start-reverse">'
            f'<path d="M0,0 L10,5 L0,10 z" fill="{t[spec[1]]}"/></marker>')
    out.append("</defs>")
    out.append(f'<rect width="{W}" height="{H}" fill="{t["bg"]}"/>')
    for eid in EDGES:
        out.append(edge_svg(eid, t))
    for nid in NODES:
        out.append(node_svg(nid, t))
    out.append("</svg>")
    return "".join(out)


def main():
    for name, theme in THEMES.items():
        path = os.path.join(HERE, f"architecture-{name}.svg")
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(build(theme))
        print(f"  architecture-{name}.svg")


if __name__ == "__main__":
    main()
