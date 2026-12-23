# Measured reference band

What the reference game looks like in numbers, from its 17 official store screenshots (listed by the store for app 979690; URLs in REFERENCE-BOARD.md). The stills are studied in a scratch folder and are not in this repository. Every figure is produced by `tools/lookcheck.py` on the still scaled to 1280x720.

Columns: luminance mean, median, 5th and 95th percentile (0 to 1, Rec.709 on display values); dark = share of pixels below 0.05; bright = share above 0.8; edge = share of pixels on a clear edge (Sobel magnitude above 0.32); sat = mean HSV saturation of pixels in the shadow (below 0.2), middle (0.2 to 0.6) and highlight (above 0.6) luminance bands.

| Still | Kind | mean | median | p5 | p95 | dark | bright | edge | sat_shadow | sat_mid | sat_high |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 00 | play | 0.332 | 0.287 | 0.120 | 0.716 | 0.000 | 0.019 | 0.255 | 0.349 | 0.343 | 0.200 |
| 01 | play | 0.316 | 0.234 | 0.006 | 0.905 | 0.169 | 0.083 | 0.379 | 0.762 | 0.483 | 0.239 |
| 02 | world view | 0.355 | 0.317 | 0.165 | 0.702 | 0.000 | 0.022 | 0.185 | 0.255 | 0.312 | 0.284 |
| 03 | menu | 0.061 | 0.022 | 0.003 | 0.259 | 0.717 | 0.001 | 0.101 | 0.937 | 0.606 | 0.279 |
| 04 | close-up | 0.274 | 0.248 | 0.098 | 0.537 | 0.000 | 0.007 | 0.146 | 0.659 | 0.644 | 0.430 |
| 05 | menu | 0.119 | 0.070 | 0.017 | 0.494 | 0.337 | 0.011 | 0.112 | 0.734 | 0.690 | 0.405 |
| 06 | menu | 0.125 | 0.103 | 0.063 | 0.292 | 0.004 | 0.000 | 0.069 | 0.392 | 0.559 | 0.319 |
| 07 | play | 0.246 | 0.215 | 0.009 | 0.570 | 0.163 | 0.008 | 0.264 | 0.717 | 0.547 | 0.397 |
| 08 | menu | 0.349 | 0.304 | 0.118 | 0.738 | 0.002 | 0.036 | 0.135 | 0.616 | 0.785 | 0.478 |
| 09 | close-up | 0.149 | 0.137 | 0.074 | 0.275 | 0.000 | 0.000 | 0.042 | 0.526 | 0.568 | 0.611 |
| 10 | menu | 0.329 | 0.270 | 0.116 | 0.798 | 0.000 | 0.048 | 0.123 | 0.402 | 0.324 | 0.145 |
| 11 | world view | 0.193 | 0.144 | 0.021 | 0.562 | 0.172 | 0.012 | 0.135 | 0.580 | 0.460 | 0.295 |
| 12 | play | 0.190 | 0.088 | 0.000 | 0.725 | 0.418 | 0.026 | 0.193 | 0.478 | 0.566 | 0.383 |
| 13 | menu | 0.178 | 0.122 | 0.072 | 0.541 | 0.003 | 0.007 | 0.093 | 0.470 | 0.627 | 0.373 |
| 14 | world view | 0.345 | 0.318 | 0.164 | 0.659 | 0.005 | 0.019 | 0.184 | 0.489 | 0.348 | 0.256 |
| 15 | menu | 0.278 | 0.222 | 0.089 | 0.642 | 0.001 | 0.005 | 0.159 | 0.444 | 0.658 | 0.555 |
| 16 | world view | 0.320 | 0.291 | 0.143 | 0.589 | 0.000 | 0.008 | 0.165 | 0.372 | 0.359 | 0.300 |

## What the numbers say

- Play-camera frames (00, 01, 07, 12) are not uniformly dim: means run from 0.19 to 0.33. What makes them read as dark is the shape of the range: the median sits well under the mean, up to 42 per cent of a frame is below 0.05, and the brightest five per cent still reaches 0.57 to 0.91. Dark base, small hot lights.
- Shadows are coloured, not grey: saturation in the shadow band is 0.35 to 0.76 and in the middle band 0.34 to 0.57. A grey haze over the blacks is the opposite of this.
- Fine detail is high wherever the game is played: edge share 0.19 to 0.38.
- Menus and close-ups are darker still and are left out of the band.

## The band (floor for our play camera, read-only once written)

Stored in `reference_band.json` and enforced by `tools/lookcheck.py --band <still>`, measured with rain off.

| Measure | Lowest | Highest |
|---|---|---|
| mean | 0.190 | 0.335 |
| median | 0.085 | 0.290 |
| p5 | 0.000 | 0.120 |
| p95 | 0.570 | 0.910 |
| edge | 0.190 | 0.380 |
| sat_shadow | 0.340 | 0.800 |
| sat_mid | 0.340 | 0.600 |

## Limits of this band

- Four play-camera stills is a small sample, and store screenshots are chosen to sell. The band will be redone from gameplay frames of the official trailer when its host can be reached.
- The share of a frame lit by small practical lights against ambient is not measured yet; no reliable way to separate the two from a still has been built.
