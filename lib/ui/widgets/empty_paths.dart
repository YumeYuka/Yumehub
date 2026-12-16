// Projected paths adapted from Moe's EmptyState.kt and Hairline UI's
// registry/empty-state-scenes.ts. Copyright (c) 2026 Hairline UI (MIT).
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
// The above copyright notice and this permission notice shall be included in
// all copies or substantial portions of the Software.
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.
part of 'empty_scene.dart';

final _tile = <_Face>[
  _Face("M-72.75 48.3 L0 90.3 L0 84 L-72.75 42 Z", "left", "line"),
  _Face("M72.75 48.3 L0 90.3 L0 84 L72.75 42 Z", "right", "line"),
  _Face("M0 0 L72.75 42 L0 84 L-72.75 42 Z", "top", "line"),
  _Face("M24.25 14 L-48.5 56", "none", "faint"),
  _Face("M-24.25 14 L48.5 56", "none", "faint"),
  _Face("M48.5 28 L-24.25 70", "none", "faint"),
  _Face("M-48.5 28 L24.25 70", "none", "faint"),
];
final _inbox = <_Face>[
  _Face("M-41.22 42 L0 65.8 L0 54.6 L-41.22 30.8 Z", "left", "line"),
  _Face("M41.22 42 L0 65.8 L0 54.6 L41.22 30.8 Z", "right", "line"),
  _Face(
    "M0 7 L41.22 30.8 L0 54.6 L-41.22 30.8 Z M0 11.2 L33.95 30.8 L0 50.4 L-33.95 30.8 Z",
    "top",
    "line",
    ring: true,
  ),
  _Face(
    "M0 18.9 L33.95 38.5 L0 58.1 L-33.95 38.5 Z",
    "hole",
    "faint",
    clipData: "M0 11.2 L33.95 30.8 L0 50.4 L-33.95 30.8 Z",
  ),
  _Face(
    "M0 11.2 L-33.95 30.8 L-33.95 38.5 L0 18.9 Z",
    "right",
    "line",
    clipData: "M0 11.2 L33.95 30.8 L0 50.4 L-33.95 30.8 Z",
  ),
  _Face(
    "M0 11.2 L33.95 30.8 L33.95 38.5 L0 18.9 Z",
    "left",
    "line",
    clipData: "M0 11.2 L33.95 30.8 L0 50.4 L-33.95 30.8 Z",
  ),
  _Face(
    "M-29.7 16.45 L-5.46 30.45 L-5.46 29.61 L-29.7 15.61 Z",
    "left",
    "line",
  ),
  _Face(
    "M24.85 12.95 L-5.46 30.45 L-5.46 29.61 L24.85 12.11 Z",
    "right",
    "line",
  ),
  _Face("M0.61 -1.89 L24.85 12.11 L-5.46 29.61 L-29.7 15.61 Z", "top", "line"),
  _Face("M-1.21 4.06 L14.55 13.16", "none", "accent"),
  _Face("M-7.27 7.56 L8.49 16.66", "none", "accent"),
  _Face("M-13.34 11.06 L-4.24 16.31", "none", "accent"),
];
final _search = <_Face>[
  _Face(
    "M-12.73 19.95 L38.19 49.35 L38.19 47.95 L-12.73 18.55 Z",
    "none",
    "line",
    dashed: true,
  ),
  _Face(
    "M50.92 42 L38.19 49.35 L38.19 47.95 L50.92 40.6 Z",
    "none",
    "line",
    dashed: true,
  ),
  _Face(
    "M0 11.2 L50.92 40.6 L38.19 47.95 L-12.73 18.55 Z",
    "none",
    "line",
    dashed: true,
  ),
  _Face(
    "M-30.31 30.1 L20.61 59.5 L20.61 58.1 L-30.31 28.7 Z",
    "none",
    "line",
    dashed: true,
  ),
  _Face(
    "M33.34 52.15 L20.61 59.5 L20.61 58.1 L33.34 50.75 Z",
    "none",
    "line",
    dashed: true,
  ),
  _Face(
    "M-17.58 21.35 L33.34 50.75 L20.61 58.1 L-30.31 28.7 Z",
    "none",
    "line",
    dashed: true,
  ),
  _Face(
    "M-47.89 40.25 L-7.88 63.35 L-7.88 61.95 L-47.89 38.85 Z",
    "none",
    "line",
    dashed: true,
  ),
  _Face(
    "M4.85 56 L-7.88 63.35 L-7.88 61.95 L4.85 54.6 Z",
    "none",
    "line",
    dashed: true,
  ),
  _Face(
    "M-35.16 31.5 L4.85 54.6 L-7.88 61.95 L-47.89 38.85 Z",
    "none",
    "line",
    dashed: true,
  ),
  _Face("M18.34 29.03 L30.3 42.7 L25.84 45.3 L13.87 31.64 Z", "right", "line"),
  _Face(
    "M21.47 16.1 L21.32 14.2 L20.86 12.33 L20.11 10.53 L19.08 8.82 L17.78 7.24 L16.25 5.8 L14.49 4.55 L12.55 3.49 L10.46 2.65 L8.25 2.04 L5.96 1.66 L3.64 1.54 L1.31 1.66 L-0.98 2.04 L-3.19 2.65 L-5.28 3.49 L-7.22 4.55 L-8.97 5.8 L-10.51 7.24 L-11.81 8.82 L-12.84 10.53 L-13.59 12.33 L-14.04 14.2 L-14.19 16.1 L-14.04 18 L-13.59 19.87 L-12.84 21.67 L-11.81 23.38 L-10.51 24.96 L-8.97 26.4 L-7.22 27.65 L-5.28 28.71 L-3.19 29.55 L-0.98 30.16 L1.31 30.54 L3.64 30.66 L5.96 30.54 L8.25 30.16 L10.46 29.55 L12.55 28.71 L14.49 27.65 L16.25 26.4 L17.78 24.96 L19.08 23.38 L20.11 21.67 L20.86 19.87 L21.32 18 Z",
    "glass",
    "faint",
  ),
  _Face(
    "M25.93 16.1 L25.74 13.72 L25.17 11.39 L24.23 9.14 L22.94 7 L21.32 5.02 L19.4 3.23 L17.21 1.66 L14.78 0.34 L12.17 -0.71 L9.41 -1.48 L6.55 -1.94 L3.64 -2.1 L0.73 -1.94 L-2.13 -1.48 L-4.89 -0.71 L-7.51 0.34 L-9.93 1.66 L-12.12 3.23 L-14.05 5.02 L-15.67 7 L-16.96 9.14 L-17.89 11.39 L-18.46 13.72 L-18.65 16.1 L-18.46 18.48 L-17.89 20.81 L-16.96 23.06 L-15.67 25.2 L-14.05 27.18 L-12.12 28.97 L-9.93 30.54 L-7.51 31.86 L-4.89 32.91 L-2.13 33.68 L0.73 34.14 L3.64 34.3 L6.55 34.14 L9.41 33.68 L12.17 32.91 L14.78 31.86 L17.21 30.54 L19.4 28.97 L21.32 27.18 L22.94 25.2 L24.23 23.06 L25.17 20.81 L25.74 18.48 Z M21.47 16.1 L21.32 14.2 L20.86 12.33 L20.11 10.53 L19.08 8.82 L17.78 7.24 L16.25 5.8 L14.49 4.55 L12.55 3.49 L10.46 2.65 L8.25 2.04 L5.96 1.66 L3.64 1.54 L1.31 1.66 L-0.98 2.04 L-3.19 2.65 L-5.28 3.49 L-7.22 4.55 L-8.97 5.8 L-10.51 7.24 L-11.81 8.82 L-12.84 10.53 L-13.59 12.33 L-14.04 14.2 L-14.19 16.1 L-14.04 18 L-13.59 19.87 L-12.84 21.67 L-11.81 23.38 L-10.51 24.96 L-8.97 26.4 L-7.22 27.65 L-5.28 28.71 L-3.19 29.55 L-0.98 30.16 L1.31 30.54 L3.64 30.66 L5.96 30.54 L8.25 30.16 L10.46 29.55 L12.55 28.71 L14.49 27.65 L16.25 26.4 L17.78 24.96 L19.08 23.38 L20.11 21.67 L20.86 19.87 L21.32 18 Z",
    "left",
    "accent",
    ring: true,
  ),
];
final _done = <_Face>[
  _Face("M-41.22 42 L0 65.8 L0 58.1 L-41.22 34.3 Z", "left", "line"),
  _Face("M41.22 42 L0 65.8 L0 58.1 L41.22 34.3 Z", "right", "line"),
  _Face("M0 10.5 L41.22 34.3 L0 58.1 L-41.22 34.3 Z", "top", "line"),
  _Face(
    "M-19.91 9.96 L-7.63 20.54 L26 -6.91 L32.3 -1.77 L-7.8 30.98 L-26.38 14.96 Z",
    "accent-side",
    "accent",
  ),
  _Face(
    "M-19.91 9.96 L-7.63 20.54 L-7.63 25.02 L-19.91 14.44 Z",
    "accent-side",
    "accent",
  ),
  _Face(
    "M-7.63 20.54 L26 -6.91 L26 -2.43 L-7.63 25.02 Z",
    "accent-side",
    "accent",
  ),
  _Face(
    "M26 -6.91 L32.3 -1.77 L32.3 2.71 L26 -2.43 Z",
    "accent-side",
    "accent",
  ),
  _Face(
    "M-26.38 14.96 L-19.91 9.96 L-19.91 14.44 L-26.38 19.44 Z",
    "accent-side",
    "accent",
  ),
  _Face(
    "M-19.91 14.44 L-7.63 25.02 L26 -2.43 L32.3 2.71 L-7.8 35.46 L-26.38 19.44 Z",
    "accent",
    "accent",
  ),
];
final _offline = <_Face>[
  _Face("M10.91 37.1 L38.8 53.2 L38.8 25.2 L10.91 9.1 Z", "left", "line"),
  _Face("M56.98 42.7 L38.8 53.2 L38.8 25.2 L56.98 14.7 Z", "right", "line"),
  _Face("M29.1 -1.4 L56.98 14.7 L38.8 25.2 L10.91 9.1 Z", "top", "line"),
  _Face(
    "M18.79 30.45 L21.22 31.85 L21.22 26.25 L18.79 24.85 Z",
    "hole",
    "line",
  ),
  _Face(
    "M28.49 36.05 L30.92 37.45 L30.92 31.85 L28.49 30.45 Z",
    "hole",
    "line",
  ),
  _Face("M-0.61 40.25 L11.52 33.25", "none", "accent"),
  _Face("M9.09 45.85 L21.22 38.85", "none", "accent"),
  _Face("M-19.4 60.2 L-1.21 70.7 L-1.21 48.3 L-19.4 37.8 Z", "left", "line"),
  _Face("M13.34 62.3 L-1.21 70.7 L-1.21 48.3 L13.34 39.9 Z", "right", "line"),
  _Face("M-4.85 29.4 L13.34 39.9 L-1.21 48.3 L-19.4 37.8 Z", "top", "line"),
  _Face(
    "M-10.31 57.75 L-15.16 67.83 L-30.31 60.48 L-38.19 49.63 L-55.77 42.98",
    "none",
    "line",
  ),
];
