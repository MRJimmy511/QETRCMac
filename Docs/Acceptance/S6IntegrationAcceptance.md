# S6 integrated implementation and continuing acceptance record

Current status at 2026-11-18: **FORMALLY ACCEPTED BY THE PROJECT OWNER,
within the final report's limited technical scope.** The owner explicitly
approved S6 after reviewing the final delivery and Astra independent review.
612 passed,0 failed,0 skipped; final candidate11 actual outputs and protection
audits are the accepted evidence. This is not complete Windows feature parity
or product-release acceptance. Earlier pending/rejected/intermediate records
below remain unchanged as history; this owner decision supersedes their status.
Decision archive: [OwnerAcceptance.md](Evidence/S1S6Closure/20261118-owner-signoff/OwnerAcceptance.md).


## Identities and preservation

- Workspace HEAD: `ffcd778c3018982f89c89d23c55043e8a57e8ba8`; it does not contain
  the whole implementation. S1–S6 work remains uncommitted and unstaged.
- Official: qETRC 1.9.10/R81,
  `8c83b979046224fa6152b1c45b43c61c5fedaf16`.
- Initial recoverable snapshot: `Evidence/S6Integration/00-before/workspace.tar.gz`,
  SHA-256 `dd43ff3e7420ee72011f1a27e64a8efe7c35d686bfd758969fd0c9bb01a4e417`.
- `36-current-protection-audit/audit.json`: all 16,485 initial files still
  present; eight initial files changed, no staged content. See the exact
  S6-only diff and function retention in `39-source-boundaries/`.
- `Domain.swift`'s only S6 change at that audit was the separately authorized
  new-document routing key `routings` → `circuits`. Loaded aliases remain intact.
- `map/` was subsequently supplied by the owner. Its original workbook is
  read-only, SHA-256
  `f0b1727199afda83b7d9aec2bdcce4c65f4a0cb14f7482cc933396e1af4931b2`.
- No commit, push, reset, clean, upstream edit or legacy-mac cleanup performed.

## Implemented scope

The new immutable scene is pure derived state. It does not own documents,
history or bindings. Canvas drawing, hit testing and full-page/current-view
output consume the shared scene and the existing S4 binding snapshot.

New production modules: `DiagramScene`, `DiagramOrdinateGeometry`,
`DiagramPresentation`, `DiagramDrawing`, `DiagramCGPainter`,
`DiagramRasterDash`, `DiagramTypography`, `DiagramLabels`,
`DiagramDecorations`, `DiagramForbidGeometry`, `DiagramCounterProjection`,
`DiagramDrag`, `DiagramPagination`, `DiagramPrinting`, `DiagramOutputEvents`.
Adapters changed in `DiagramCanvas`, `DiagramExport`, `DiagramWorkspace`,
`WorkspaceView`, `WindowState` and the application commands.

Covered implementation includes page-relative seconds, periodic clipping,
explicit page railway order, ordinate rulers and fallback, bounded labels,
per-run endpoints, routing links, forbids, Qt pen/type inheritance, cosmetic
and NoPen semantics, paint-order hits, selected handles, revision-checked
second drags, explicit export scopes, native vector PDF and printing.
No S3 time, S4 binding, S5 algorithm or Session/Registry ownership rewrite.

## Actual automated evidence

`41-full-final-20261115/result.json` and its raw `full.log` establish:

- 606 passed, 0 failed, 0 skipped; process exit 0.
- Source/test manifests before and after match.
- Nine identity-checked harnesses executed 303 times:
  config 7, types 38, semantics 79, TrainTime 1, endpoints 21,
  integration time 14, binding 38, algorithms 44, scene 61.
- Of 61 scene harness executions, **60 actually render native scenes**;
  one explicitly refuses an unsafe empty-page input. It is not counted as
  native geometry equivalence.
- Frozen 710-file verification before and after is in that run's upstream JSON.
- Full log SHA-256:
  `b702c98957df7be77efb0ea493715fee8dfe918aa18be6cc0b012f244be26564`.

This is the final full run **before** the new workbook test. After adding that
test, `43-map-directed` failed with 45 issues. The 606 result must not be cited
as proof that the enlarged current test input set passes.

Historical failures remain: baseline label nonprogress, intermediate font
overflow, raster contour mismatches, empty-page signal 11, `27` full candidate,
and `32` launcher directory preparation error. `32` is not 61 renderer defects.

## Native geometry and raster evidence

Probe build identities: `31-empty-page-safety-seal/probe-identities.json`.
It calls frozen DiagramWidget/TrainItem with actual app default type
initialization. It is a headless native scene harness, not a Qt GUI session.

`38-pixel-current/summary.json` checks applicable per-run nontext contours with
the predeclared ≤1 device-pixel tolerance. All applicable runs pass. Cases with
no visible run are not positive contour evidence. Text and endpoints are
excluded from this ROI metric. `final-full-output-identity.json` confirms all
60 available Qt/Swift PNG pairs are byte-identical to the corresponding 41
outputs. Retina cases use actual DPR2 images, not doubled logical tolerance.
This does not prove whole-page pixel equality for grid, hatch, leaders or text.

`40-font-environment/` records public CoreText font resolutions and actual font
file hashes. Substitution is shown to the user, not normalized into documents.
Vector tests check logical PDF dimensions, paths/fonts, searchable Chinese and
Latin text, no embedded page bitmap, and stable repeated PNG bytes.

The native empty-page boundary is detailed in
`31-empty-page-safety-seal/EmptyPageBoundary.md`: official `nowItem` is not
initialized when no railway calls setHLines, but axis updates dereference it.
Both earlier signal-11 and occasional successful native runs are retained.
The harness now explicitly refuses construction; Swift's bounded empty-page
policy is tested independently and is not described as Qt equivalence.

## Final-build real GUI evidence

Build05 actual executable SHA-256:
`5b19486d7d41bb7ed7c9ee9e1bf7d13f55a55594978dc7d15b87deae5adbe440`.
Exact source identities: `GUI/build-candidate-05/identity.json`.

The temporary filename is S6-Renderer-Validation.pyetgr; the source fixture's
actual railway/window name is **S5-R1** and its train is **S6-GUI**. This was
verified before input actions. The driver expectation was corrected; no title,
selection or business model was injected to manufacture a GUI result.

| Action | Actual evidence | State |
| --- | --- | --- |
| Real one-second drag | round05-07/08: departure 00:27:31 → 32 | Passed |
| Native menu Undo | round05-09/10: back to 31 | Passed |
| Native menu Redo | round05-11/12: back to 32 | Passed |
| Native menu Save | round05-15, disk round05-after-save.pyetgr | Passed |
| Native close and system-file reopen | round05-17/18/19/20 and lifecycle events | Passed; Inspector 32 |
| Save preserves note/track | disk retains S6保留 and track 1 | Passed |
| Native full PNG dialog | round05-21 onward, actual Save screenshots | Opened; output not confirmed |
| Native PNG cancellation | round05-33, export.cancel event | Passed; no checkpoint change |
| Native Print preview | round05-34/35/36, actual Print screenshot, 1 page | Opened; content layout not signed off |
| Native print cancellation | round05-37, print.begin/cancel identities equal | Passed |
| Hardware printing | No Printer Selected | Not performed |
| Zoom | round05-38 safe refusal; 39 capability read; 40/41 normalized AX test | Needs final visible-result check |
| Final native PNG/PDF successful files | No confirmed selected URL/output yet | Pending |
| Full modifier/scroll/multiwindow matrix | Partial older and automated evidence only | Pending final consolidation |

After Save and reopen the disk SHA-256 is
`9669b006934244da0b2102a6954f1e7b25a36fa947c46f22045e29086708affc`.
Original candidate input remains archived with SHA-256
`10d157a00f4959f3d3c22f6931234090a5ab34442d25b2ed6e4d1438a368edf6`.

The initial use of menu title 存储 was refused without writing; inspection found
the real menu 保存, which was then used. Public activation/AX failures are
preserved, not counted as passed actions. The unconfirmed Save directory still
reported Documents after attempted navigation, so Save was never pressed and
the export was cancelled. No files were knowingly written there.

Earlier candidates' drag/print evidence is retained but not substituted for
final build validation. The native print preview's thin full-day diagram is
also affected by the missing-page/root-config issue below; merely opening the
preview does not establish correct requested 2-hour layout.

## Real workbook expansion and blocking findings

`42-map-fixture/` archives all nonempty cells/merges from 166 sheets and 245
train-header blocks. It creates a **partial first-block fixture**, 14 trains,
5 stations, with synthetic equal spacing explicitly identified. It does not
claim a complete workbook importer or real line mileage. 35 abbreviated or
absent time cells are explicitly not converted. No hours, endpoint declarations
or missing counterpart times are inferred.

Native output `42-map-fixture/qt-result.json` actually succeeded. Swift/native
integration then failed in `43-map-directed`; both sides' images/PDF/raw paths
are preserved. Two independent causes were established:

1. **S6-MAP-001, existing missing-page configuration defect.** With no pages
   and root seconds_per_pix=30, Domain.swift's fallback materializes a default
   page with 25, bypassing its existing effective-config parser. Qt's actual
   MainWindow reset invokes Diagram::createDefaultPage using the root config.
   The same faulty fallback exists in the S6 initial snapshot. S1's previous
   matrix covered existing pages with missing configs, not absent pages.
   This affects requested widths/time windows; it cannot be fixed only in
   Workspace without risking display/edit/save divergence. Minimal extra
   authorization has been requested; no such production fix has been applied.
2. **Unknown-clock defense, not an instruction to copy Qt's unsafe path.**
   Some extracted trains lack arrival/departure values. Swift retains unknown
   and rejects that train's geometry under the approved S3 policy. Qt can
   create a 23:59:59-to-daytime wrapping path from its invalid value. Unknown
   records must be tested as retained/safely rejected; only fully computable
   records should receive a positive native geometry equivalence assertion.
   Do not fill midnight, copy counterpart time, or infer timetable endpoints.

Wikipedia references and unresolved chainage are in
`42-map-fixture/wiki-mileage-status.json`. Do not mix Baocheng and Lanzhou–
Chongqing kilometre origins or call synthetic point spacing surveyed mileage.

## Remaining acceptance gates

Resolve S6-MAP-001 through explicit scope approval; preserve and classify
unknown-clock native differences; run the enlarged full input set to zero
failure/zero skip; finish actual native PNG/PDF files and validate their URLs,
dimensions and vector content; consolidate final GUI zoom/scroll/modifier and
multiwindow evidence; recheck all final source/binary/reference identities and
old protection inputs; obtain updated Astra read-only final review.

The NSTableView reentry warning is reproduced on load/reopen; no causal data
loss was established, and no broad table rewrite was made. Cross-platform
antialiasing and unverified font environments remain disclosed limitations.
No S6 signoff, product-equivalence claim, commit, push or next-stage start.

## Owner-authorized missing-page closure and candidate06 addendum

The owner explicitly replied **授权最小修复并验证** to the missing-page scope
extension. `Domain.swift` now constructs an inherited page input for absent or
empty pages, then reuses the existing page parser and configSource. Existing
pages' rules, time values, binding, transactions and save ownership are unchanged.
The original missing-page failure and the old source/test inputs are retained.

- `44-missing-page-before`: two argument cases, 20 issues, actual exit1.
- `45-missing-page-after`: two test functions pass, including both missing-page
  variants, real SaveService files, inherited root extension, edit detachment,
  Undo/Redo, checkpoints and reopened values.
- The original workbook test before classification is archived in
  `43-map-directed/workbook-test-before-classification.swift`. Its normal
  equivalence target was incorrectly applied to unknown clocks. The new test
  explicitly asserts 8 unknown trains have no strokes, preserves all 14 trains'
  clock states/empty endpoints, and compares every segment of the 6 complete
  trains to the actual native reference. This follows approved S3 policy;
  it does not make the eight native invalid-time paths equivalent.
- `46-full-missing-page-fix-20261116`: **608 passed, 0 failed, 0 skipped,
  exit0**, 162 source/test inputs identical before/after. Nine actual harnesses
  execute 304 times: the original eight total242, scene62. Scene62 comprises
  61 native scenes and one explicit empty-page safety refusal. The workbook
  is one scene with six trains in the positive equivalence class.
- Full-log SHA-256:
  `39945751558e67254f8d09227aabf6054fbcffdca4fb45dbbc843a07b5c2d854`.
- `prior-roi-output-identity.json` proves the original 60 Qt/Swift image pairs
  still match the prior ROI-checked outputs byte-for-byte. No pixel tolerance
  was relaxed for the new workbook.

Candidate06 contains that production fix. Exact identities are in
`GUI/build-candidate-06/identity.json`; executable SHA-256:
`238f1d4cdde40a5410f79af9c0d859cde974762aa53ef8018fe5f6f1ae488268`.
Its actual initial screenshot shows the root-configured 0–2 hour window.
`GUI/round06-chain-result.json` records the successful real one-second
drag→Undo→Redo→native Save→native close→system reopen→Inspector32 chain.
The final saved-file hash is
`8fc9877d6201a850a83e8e5606ee9cb33f63058928e355bba4423fe331b0b507`.

The old candidate05 was normally terminated and verified absent before06.
Candidate05's zoom125% and print cancellation remain genuine historical
evidence, not substitutes for candidate06 final output tests.

The directory-navigation blocker was independently localized with AX geometry
and CG hit ownership: the intended sidebar point was covered by another
process's window. No click was sent, no guard was disabled, and no other app
was moved or closed. Normal public activation/raising was attempted. Further
testing may only reposition the owned test panel through public APIs and must
continue checking actual unobscured ownership before any click.

The independent Astra addendum approves the minimal missing-page repair and
the complete/unknown test classification, and verifies the 608-run evidence.
It still withholds overall S6 signoff pending final output/GUI/identity gates.

## macOS modifier closure and 2026-11-17 resume

The remaining physical-modifier issue was confirmed against Qt6.7.3's
[`QAppleKeyMapper`](https://raw.githubusercontent.com/qt/qtbase/v6.7.3/src/gui/platform/darwin/qapplekeymapper.mm)
and frozen DiagramWidget/TrainItem. No upstream override of the default
Control/Meta swap is present. A pure gesture helper first preserved the old
behavior; the new contract test actually failed with seven issues in
`47-mac-modifiers-before`. The fix changes only the native gesture adapter:
physical Command now corresponds to Qt logical Control. Time calculations,
transaction behavior and actual arrival/departure point identities are unchanged.

`48-mac-modifier-seal` adds public Qt `QKeySequence::NativeText` outputs to the
real scene harness: Ctrl renders `⌘J`, Meta renders `⌃J`, and the swap-disabling
attribute is false. This does not simulate a physical drag. `49` passes all
22 S6 test functions; `50-full-mac-modifiers-20261116` is the latest full run:
**609 passed, 0 failed, 0 skipped, exit0; 163 matching source/test inputs**.
All nine probes actually execute304 times, scene62 =61 native scenes +1 safety
refusal. Full-log SHA-256:
`dd10bcad238097766320f1d38f1ff9eccfb334aca71fe3b34d9c511ed7191967`.

Recovery checkpoint `51-quota-checkpoint-20261116` retains working/staged diffs,
Git inventory and a source overlay archive, SHA-256
`24d35dcf99cf1f81966bb8ef58dfd8fa6ff56577264eb50a33bb1fa7336beb0c`.
On resume, `52-resume-audit-20261117` confirms all163 inputs still match and
candidate07's compiled source identities match current production.

Candidate07 executable SHA-256:
`dcbcf563a9b2112e7476ac18d3c71656385196108edaae2b111b90a12bf8bd96`.
It includes the Command adapter and missing-page fix. Its first GUI sequence
was **blocked before any edit**: public activation failed and AXWindows
returned AXApplication instead of the real window. Public raise and a guarded
row focus attempt also refused without mouse events. Original failure logs
are preserved. The owner has been asked to foreground the actual S5-R1 test
window before a fresh, separately named sequence; do not overwrite the first
round07-chain-result or count it as passed.

`53-reference-protection-20261117` revalidates all nine current reference
identities and710 upstream inputs. No initial file is missing. It additionally
observes a root `.DS_Store` metadata difference, whose cause is not attributed;
the file is retained, not restored or cleaned. Legacy-mac's metadata is not
among the changes. This cache difference must not be reported as a source or
history-file modification, nor hidden behind a claim that every initial file
is byte-identical. Exact hashes are in root-metadata-note.json.

### Actual native PNG and old-candidate state provenance

File-panel directory operations exposed another environment limitation: rows
can exist outside their scroll viewport; declared AXOpen/scroll operations
actually returned `-25205`. Do not label all such errors permission rejection
or product defects. Offscreen clicks were refused. A new isolated directory
was then created under the project with an early-sorting unique name and
selected through actual native directory navigation (no absolute path put
into the filename field). Exact creation record: `GUI/output-directory.json`.

`GUI/round06-24-png-isolated-directory` actually selected and wrote
`AA-QETRC-S6-OnlyTest-0rjl5dn2/round06-native-full.png`, 61,433 bytes,
1356×600 pixels, SHA-256
`f0651ffe79e540e4c74441f180655b86ed5578253b1a0f6f610fb39aae5a3fe1`.
The actual selected URL is recorded in `round06-output.jsonl`; this is genuine
native GUI output from build06, **not final-build07 export acceptance**.

At selected/written callbacks the document was already dirty, generation2;
the metadata is unchanged across the write. On resume the isolated in-memory
document contained an additional `S6-GUI-副本` shifted300 seconds, while the
original train remained unchanged. Its origin/time of creation was not logged
and is not attributed to the application or user. Normal Save preserved this
state as `GUI/round06-resumed-saved-state-20261117.pyetgr`; the exact difference
is `round06-resumed-state-diff.json`. Earlier one-train input and saved files
remain intact. The exported PNG visually contains the prepared one-train
image; no claim is made that its content equals the later two-train state.

The old app was normally terminated before candidate07 launch. Candidate07
uses a fresh one-train input; its driver now checks the actual visible count
and saved train count to detect intervening changes. Only the newly created
temporary output directory may be archived after testing; historical Documents
files and the supplied workbook must not be moved or removed.


## 2026-11-18 actual output closure and viewport follow-up

The owner foregrounded candidate07. Normal duplicate-open routing reactivated
the same test window without changing its saved file. Actual one-second drag,
Undo, Redo, Save, native close and system reopen are preserved in round07r1;
the original script's wrong lifecycle-log basename remains a failure, with the
real close event and remaining reopen independently recorded in the supplement.
`GUI/round07-modifier-result.json` passes the actual physical Command+Shift
prefix operation: first two stops advance one second, the last remains intact;
Undo, zero-delta drag preserving redo, Redo, Save and reopen retain all six
clocks. No non-time JSON business fields change.

### Actual native output evidence (not probe substitutes)

- `round07-outr2` completes actual native print preview and cancellation,
  full-page PNG and PDF saving. PNG1356x600 and PDF678x300 logical points.
  It subsequently fails a **driver** assertion: persistent visibility count
  is not search-result count. This failure is retained.
- `round07-outr3` checks the actual sidebar row rather than that count. Search
  removes S6-GUI from the list; clearing it restores the row. The full-page
  filtered PNG is byte-identical to the unfiltered PNG, hash
  `f3b945cf4042a6259e42523726ff5513107a6288a808e5a989631f2f8243a392`.
  Its early panel observation and the later geometry issue below are not passes.
- Candidate08 adds optional read-only `export.prepare` diagnostics. Actual
  current-view PNG1116x750 and PDF558x375 at125% are recorded in round08-06/09.
  Although basenames begin round07, their executable is **candidate08**,
  `4f36c90139954a286eb0f03ac1bb2c32b101fc382066f571f26827524ac015c8`.
  `round08-native-files-inspection.json` independently parses those files:
  real fonts/searchable Chinese, no Image XObjects, no filtered train text,
  correct PNG/PDF dimensions. These are actual GUI writes.
- New isolated large-page fixture has12hours and200points/km, hash
  `d357903f71276b6a0cbc9f5e01dd178d62f9ecd24d390c5aa88aa94a1ae15983`.
  Native tile print preview says **All 2 Pages**, screenshot and actual Cancel
  in round08-18/20. There is no printer, so no hardware print claim.
- Actual paged PDF has3 pages, each966x6180 points, fonts/text and no bitmap
  XObject. `round08-paged-inspection-r1.json` verifies this. The first checker
  incorrectly used the2hour678point width for4hour pages and failed; its script
  is retained, not described as a product failure.
- Two actual windows in round08-33/34 show S6-R2 at100% and S5-R1 at125%.
  They remain different documents; their input hashes are separately recorded.

### S6-VIEWPORT-001: transient layout and missing current-view crop

Actual candidate08 export after scrollbar changes records viewport
(0,0,558,0), despite a2118x6180 valid scene. Export refuses; no target written.
Candidate09's first value-capture/zero-size check is insufficient: its actual
viewport stays nil, and the old output API would interpret nil as full page.
That native Save panel was not used to write an incorrectly scoped output.
No data loss is observed. The failed attempts remain in the GUI directory.

Final minimal repair is confined to S6 presentation:

1. `DiagramViewport.Measurement` carries both contentFrame and viewportSize;
   equality therefore notifies when visible size changes without content changes.
2. Optional preference default and reduction do not replace a valid measurement
   with a default nil. Nonfinite/zero measurements do not overwrite WindowState.
3. Current-view PNG/PDF/print explicitly refuse an unmeasured viewport, rather
   than silently substituting the whole page. Full-page behavior is unchanged.
4. Optional diagnostic events record real geometry and identity, without choosing
   a URL, modifying a model or weakening any safety check.

`55` preserves a CGFloat.infinity test compile ambiguity; `56` fixes that test
syntax and actually fails5 assertions under the old calculation. Exact before
sources are retained. `57` passes the initial guard test. `59` passes all3 final
viewport tests, including size-change notification and no-panel/no-history
rejection of unmeasured current output. No old assertions are weakened.

`60-full-composite-viewport-20261118`: **612 passed,0 failed,0 skipped,exit0**;
**165** source/test inputs identical before/after and matching current files.
Nine sealed probes actually execute304 times:61 actual native scene comparisons
and1 explicit unsafe-empty-page refusal. Raw full log SHA-256:
`d8d245b3f9ec2aab4b0170d70994b016bcc3808a6a756c64c0dd60656b80a149`.
The intermediate609 and610 runs remain valid for their own earlier inputs.

Candidate11 executable:
`0e3cb58e79c4a554e171f1ca87366c287e8093a0bb856b01783e85423bdc22f5`.
Its composite measurements actually report558x594.5. This **does not yet prove**
final scrolling/resize export succeeds. Public foreground activation failed;
the driver refused all input. A fresh guarded retry also stopped at its first
foreground check. The owner has been asked to foreground the final test window.
No permission bypass, blind mouse action, or model selection injection is used.

Astra independently checked the final composite repair, all165 inputs,612 result,
log hash and nine-probe executions. No new source blocker was found; final GUI
crop/resize output and normal process exit remain required before overall S6
acceptance. This is **not** a final S6 signoff.


## Final candidate11 actual GUI closure (2026-11-18 afternoon)

This section supersedes earlier pending foreground/scroll/resize statuses,
without deleting those original failed attempts. No production or test changes
have occurred since the612-test `60` run.

The owner foregrounded the exact test app. `GUI/round11r2-result.json` passes:
public scrollbar operations actually move the view, the owned native Save
panel selects an exact isolated URL, and the PDF is written. Captured viewport
is **(787.5,2800,558,594.5)**, within the2118x6180-point large page. There is no
nil/default-full-page substitution and no zero-height crop.

`GUI/round11r3-result.json` passes the remaining sequence:

| Actual operation | Actual result | Evidence |
| --- | --- | --- |
| Current PNG after scroll |1116x1189 pixels; measured558x594.5pt crop|round11r3-04 / file inspection|
| Resize owned native window, without scrolling again |1120x772 ->1220x692; actual canvas658x642.5|round11r3-05/06|
| Immediate current PDF after resize |658x642.5pt; origin remains787.5,2800|round11r3-08|
| Immediate current PNG after resize |1316x1285 pixels, matching actual AX canvas|round11r3-09|
| Model/history/checkpoint preservation |same Session,documentID,stateID,generation1,isDirty=false and sourceURL in real selected/written events|round11r3-result and round11-output.jsonl|
| Source file unchanged |SHA d357903f71276b6a0cbc9f5e01dd178d62f9ecd24d390c5aa88aa94a1ae15983|driver and62 audit|
| Normal test-app exit |normal terminate then public app enumeration empty|round11-final-normal-quit;round11-quit-verified.log|

The visible area grew vertically despite the outer window shrinking vertically,
because its toolbar reflowed on the wider window. Expectations use **actual AX
canvas bounds**, not guessed window-height subtraction. No tolerance changed.

Independent actual-file inspection `round11-files-inspection-r1.json` verifies:
MediaBox sizes above; five real font resources in both PDFs; no Image XObjects;
PNG dimensions exactly2x logical crop dimensions. Decoded real content streams
contain `1 0 0 -1 -787.5 3394.5 cm` and
`1 0 0 -1 -787.5 3442.5 cm`, respectively, proving the measured scroll origin is
actually applied to vector content. Their raw content is retained separately.
The first inspector had a Swift pointer-parameter compile error; its stderr is
retained, and it is not counted as a product defect or passed inspection.

Actual output originals remain in the agent-created temporary directory;
copy-only evidence archive `GUI/NativeOutputs11-20261118/index.json` records
all four final files with original selected URLs, SHA-256 and exact copies.
Historical outputs and failure screenshots are preserved.

`62-final-gui-seal-20261118/audit.json` freshly verifies official710/710, all165
formal inputs matching current source/tests, candidate11 source and binary,
nine current reference binaries,612/0/0 exit0 raw-log hash, original16485 files
present, workbook hash unchanged, empty staging and clean diff check. The
previously disclosed root .DS_Store change remains preserved and unattributed;
legacy-mac's original metadata is not changed or cleaned. HEAD remainsffcd778.

All executable GUI/output gates identified in Astra's previous review are now
closed with actual native evidence. Its last turn verified r3 but hit a usage
limit before issuing a final conclusion. The final independent-review step is
being resumed after the indicated recovery time; a quota error is neither a
technical failure nor an independent acceptance. Until that conclusion is
actually received, S6 is **not declared finally signed off**.


## Final delivery and stop

The same independent Astra reviewer resumed after the quota interruption,
reviewed all final remaining gates and **recommends limited S6 acceptance**.
See `S6IntegrationAstraReview.md`, final section. No remaining technical
acceptance blocker was found. This supersedes the immediately preceding
pending-final-review status; the quota interruption itself was not a pass.
The owner's formal signature is not assumed.

### Final scope and evidence map

| Area | Limited result | Primary evidence |
| --- | --- | --- |
| Native Qt scene geometry, clipping, run identity and decorations |61 actual scene comparisons; 0.01pt contract retained|60/scene-cases and invocation records|
| Raster contours |Applicable nontext ROIs within1 physical pixel; text/endpoints not subsumed|38-pixel-current; sealed output identities|
| Fonts/vector text |Explicit resolved fonts/fallback; genuine PDF font/text/path structures|40-font-environment;actual-file inspections|
| Real second and physical modifier gestures |drag,Undo,no-op preserving redo,Redo,save,close/reopen|GUI/round07-modifier-result.json;round07r1 reopen supplement|
| Scope separation |full filtered/unfiltered bytes equal; current excludes temporary-filtered train|GUI/round08-native-files-inspection.json|
| Final scroll and resize |actual origin and bounds immediately applied to PNG/PDF|GUI/round11r2-result;round11r3-result;round11-files-inspection-r1.json|
| Pagination/printing |3-page vector PDF; actual2-page native preview and Cancel|round08-paged-inspection-r1;round08-18/20|
| Window isolation |A125%,B100%,two real documents|round08-33/34|
| Full regression |612 passed,0 failed,0 skipped,exit0;165 inputs|60-full-composite-viewport-20261118|
| Reference execution |9 probes304 calls,61 native scenes+1 safety refusal distinguished|60/result.json and invocations|
| Protection/recovery |710upstream,165inputs,16485initial files present; source overlay|61 and62 audit;00-before snapshot|

New production modules number16: the15 derived/presentation adapters listed
earlier plus `DiagramViewport`. Six S6 test source files
are retained:Scene,QtScene,MacModifier,MissingPageConfig,WorkbookScene,Viewport.
The baseline587 tests remain represented; final count is612, a net25 additional
tests. Qt harness/build/mandatory acceptance scripts and all original red/green
logs remain available. The two Domain changes were separately authorized
minimal S1 compatibility repairs, not an unapproved model rewrite.

### Explicit residual boundaries

- Frozen Qt's unsafe empty-page construction is not run or claimed equivalent.
  Swift's independent bounded handling is separately tested.
- Unknown/incomplete train clocks retain S3 safe refusal. The workbook fixture
  does not claim a full Excel importer, complete mileage or all railway data.
- GUI samples and measured fonts/Retina ROIs do not establish every font,
  theme, monitor, accessibility setting, macOS version or whole-image equality.
- Physical printer/driver output was not executed: no printer was available.
  Actual native preview, fit/tile page count and cancellation are proved.
- NSTableView reentrancy warnings still occur. No established data-corruption
  attribution or broad table rewrite is claimed; retain logs for later work.
- The agent-created shallow output directory remains intentionally preserved;
  original selected URLs and copy archives are indexed. No real user files or
  historical failed evidence were deleted, moved or overwritten.
- This stage does not claim all Windows UI commands or every business feature
  are fully ported, nor remove previously disclosed S1–S5 safety/product limits.

Final HEAD remains `ffcd778c3018982f89c89d23c55043e8a57e8ba8` with all existing
uncommitted work preserved; the HEAD alone is not the delivered implementation.
No commit/push/reset/clean/upstream edit/legacy cleanup was performed. Staging
remains empty. No next-stage development is started. Work stops after sealing
this delivery, for the owner's review.


## Owner formal acceptance and stage closure — 2026-11-18

The project owner has now explicitly accepted S6 within this final report's
limited scope, after reviewing the final delivery and Astra review. Earlier
“awaiting owner decision” statements are historical and are superseded by this
section. Raw failures, review corrections, quota interruption and successful
resumed review remain preserved; none is rewritten into a different outcome.

Accepted basis: `60-full-composite-viewport-20261118` (612/0/0,exit0,165 inputs,
9 probes304 calls), candidate11 actual GUI/output records, `62` protection audit
and `63` delivery seal. No additional tests or GUI work were performed merely
to record acceptance. Independent review is technical peer review, not a
separate certification body or release guarantee.

The closeout freezes the actual uncommitted S1–S6 workspace rather than HEAD
alone. Recovery snapshot, Git history bundle, exact input/hash manifests,
original Git differences and restoration instructions are under
`Evidence/S1S6Closure/20261118-owner-signoff/`. See
[S1S6DeliveryStatus.md](S1S6DeliveryStatus.md) for overall delivery and limits.

No production/test modifications, commit,push,reset,clean or automatic next
phase is authorized or performed by this closure. S6 is closed; further work
requires a new explicit direction from the owner.
