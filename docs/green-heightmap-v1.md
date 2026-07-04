# `green-heightmap-v1` data format

One JSON file per green. The app decodes these into `GreenData`
(`GreenReader/GreenReader/Model/GreenData.swift`).

```json
{
  "format": "green-heightmap-v1",
  "course": "Westhaven",
  "hole": 1,
  "gridWidth": 120,
  "gridHeight": 101,
  "cellSizeMeters": 0.209,
  "elevationsMeters": [0.0, 0.0213, ...],
  "mask": [0, 1, 1, ...],
  "stats": {
    "minElevM": 0.0,
    "maxElevM": 0.55,
    "assumedGridSquareYds": 5,
    "source": "GHIN auto-extract",
    "lidarCorrected": { "tiltScale": 1.36, "lidarTiltPct": 1.2 }
  }
}
```

| Field | Meaning |
|---|---|
| `elevationsMeters` | Row-major, length `gridWidth × gridHeight`. Row 0 is the top of the source map. Relative meters (min = 0). |
| `mask` | Same layout; `1` = putting surface, `0` = outside. A quad is rendered only when all four corners are masked `1`. |
| `cellSizeMeters` | Real-world size of one grid cell (~0.21 m). |
| `stats` | Optional/informational. `lidarCorrected` present on 13 of 18 holes. |

## Coordinate convention (matches the renderer)

- grid x → world **+X**, grid y (row) → world **+Z**, elevation → world **+Y**
- mesh centered at origin: `px = x·cell − W·cell/2`, `pz = y·cell − H·cell/2`
- triangles wound counter-clockwise viewed from above (+Y)

## Slope color scale (GolfLogix legend)

Slope % = ‖central-difference gradient‖ × 100, per grid cell.

| Slope % | RGB |
|---|---|
| < 0.5 | 255, 255, 255 |
| 0.5–1.5 | 140, 200, 220 |
| 1.5–2.5 | 76, 145, 65 |
| 2.5–3.5 | 240, 200, 70 |
| 3.5–4.5 | 230, 150, 70 |
| 4.5–5.5 | 215, 110, 60 |
| 5.5–6.5 | 200, 60, 50 |
| > 6.5 | 150, 40, 35 |

The single source of truth for these bands in code is
`GreenReader/GreenReader/Rendering/SlopeColor.swift`.
