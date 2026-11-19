# S6 integrated implementation contract

Approved scope: frozen Qt 1.9.10/R81 renderer, interaction and output. Official
commit: 8c83b979046224fa6152b1c45b43c61c5fedaf16. The S6 starting point is the
entire uncommitted workspace, not HEAD ffcd778 alone. S1–S5 evidence is immutable.

## Measurements fixed before implementation

- Geometry uses logical points, scene origin at page top left, increasing x
  toward later time and increasing y down the ordered page railways.
- Time projection uses the page start and document period in integer seconds.
  Invisible parts are clipped to the page plotting rectangle. Separate runs
  never acquire a connecting line through a railway gap.
- Identity, path connectivity, run direction, labels and visibility must match
  the frozen reference exactly. Finite path/clip coordinates tolerance: 0.01 pt.
- On a common installed font, text bounds tolerance: 0.5 pt. Font substitution
  is reported, not silently accepted as an equivalent font.
- Raster comparison uses explicit sRGB, fixed logical size and DPR. Non-text
  critical contours tolerance: 1 device pixel; individual missing content is
  always a failure regardless of whole-image similarity. Text antialiasing is
  reported separately. Deterministic repeated output is required per backend.
- Inverse time projection tolerance: 0.5 second before integer rounding.
  Submitted integer seconds must match exactly. One completed drag is one
  existing transaction; cancel, invalid and zero-change create none.
- Full-page export ignores temporary filters/selection. Current-view export
  retains the visible subset and selection annotations, and explicitly captures
  viewport/scale. Both consume the same whole-document binding snapshot.
- PNG pixels = declared point dimensions × declared DPR. PDF uses logical
  point MediaBox and vector paths/text, not a single embedded page bitmap.
  Printing uses the same scene with explicit fit/tile policy and native cancel.
- Zero/non-progressing layout is bounded. A zero label step uses a measured
  positive collision clearance. Non-finite or unsafe output dimensions reject
  with a diagnostic before allocation. These are defensive policies, not claims
  that Qt's potentially undefined or hanging paths are numerically equivalent.

## Checkpoints and protection

S6-A snapshot and official scene probe; S6-B geometry; S6-C labels/styles;
S6-D gestures; S6-E vector/export/printing; S6-F full regression, real GUI and
Astra independent audit. These are internal checkpoints without approval gates.
All reference failures, before/after outputs and test inputs use fresh evidence
paths under Docs/Evidence/S6Integration. No reset/clean/commit/push. No edits to
upstream, legacy-mac, authoritative time/binding/algorithm/session ownership.

Stop only the affected branch for protection mismatches, data loss, an official
semantic ambiguity requiring a new policy, or a necessary change to signed-off
core ownership/algorithms. GUI permission failures are pending GUI validation,
never test passes. Retain all 587 prior tests and eight reference probes; new
scene calls and GUI actions are counted separately. No S6 completion claim until
the integrated gates, including actual GUI/output and independent audit, pass.
