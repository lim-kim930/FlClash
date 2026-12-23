# UI Frame Budget

A frame is 16 ms at 60 Hz and 8 ms at 120 Hz, and on Android the UI isolate runs on the platform's main thread. The
bar for a push, a pop, a sheet, a menu or a tab switch is no dropped frame while it moves and at most one as it
starts. From the press to the first frame that moves, one vsync may be missed: that is where a page's first build and
the snapshot of the page it covers land, and a frame late there delays the motion rather than breaking it, provided
the still frames are split so that only one runs over. From the first moving frame until the last bar item has faded
in after the route settles, every frame stays within 8 ms, since one over shows as a skipped step at the spring's
fastest; that holds for whatever else moves meanwhile, such as the menu a push was opened from closing. Most
frames this app has dropped were not spent computing: a page built every row it had, rebuilt the whole screen for
one edited item, repainted a route for one spinner, blurred offscreen per tile, or received its data halfway
through its push. Check a UI change against these before moving anything to an isolate:

- Build what is on screen. A list that grows with the user's data is a lazy sliver (`SliverPrismList`,
  `generateSliverSection` in `prism_ui/lib/list.dart`, `ListView.custom` with an `itemExtentBuilder` for a
  strip of chips), never `ListView(children:)`, a `Column`, `generateSection`, or a `SliverMainAxisGroup` whose
  children all build at once. A settings page of a fixed 15 to 30 rows is bounded and stays eager.
- Lazy lists go through `prism_ui/lib/prism_list.dart` (`PrismListView`, `SliverPrismList`, and the
  reorderable pair): Flutter's `ListView.builder` and `SliverList` lay out every row a scrollbar drag passes, about
  250 rows a frame on a 5000-row list, where these place the skipped rows at `estimatedItemExtent`. Give rows of one
  fixed height `itemExtent`, and a gap between rows `gap`, not a separator. `test/lint/prism_list_test.dart` holds
  the few short lists allowed to stay on Flutter's.
- Rebuild what changed. Editing one item rebuilds that row: a row whose inputs are equal returns its last subtree
  through `MemoBuilder` (`prism_ui/lib/builder.dart`), with everything its builder reads from outside its own
  context in `inputs`. A value one widget shows, such as the current group or a test in progress, is watched by that
  widget through a narrower provider or a `ValueNotifier`, not by the page. Content laid out inside a sheet takes
  `WidthBuilder`, not `LayoutBuilder`, since a dragged sheet lays it out at every height.
- Repaint what moved. A rebuild under a `LayoutBuilder` repaints the nearest repaint boundary (Rebuild Scopes in
  `.agents/architecture.md`), so anything that animates for long, such as a spinner, a live value, or a card in a grid
  where any card animates, sits in a `RepaintBoundary` of its own.
- Keep the raster cheap. Impeller pays each offscreen pass again every frame and has no raster cache. A shadow is drawn
  with `drawRSuperellipse` (`.agents/surfaces.md`); a blur repeated per tile is a `MaskFilter.blur` on the shape, not an
  `ImageFilter.blur` layer; `Opacity` over a subtree, a translucent glyph, and an `SvgPicture` with a `colorFilter` each
  cost a layer. A page that scales as a whole is drawn from a `SnapshotWidget` while it scales,
  since Impeller rasterizes text again at every step of a scale.
- Keep transitions clear. Page Arrival in `.agents/architecture.md` is binding: a push never waits for a load, as a
  page waiting on its data slides in with a spinner and mounts its content once the route settles
  (`NullStatusSwitcher`), a feed holds its refreshes while its route moves, and the editor mounts once its route
  settles. A route's transition wrapper keeps one structure for every state: switching it moves
  the page under a `GlobalKey`, which rebuilds every element with an inherited dependency.
- Split a first screen that overruns a frame. A first screen that takes more than 8 ms to build and lay out is built
  in parts, each part one frame: `NextFrame` mounts its child a frame after itself, and `ArrivalHold` holds a push still
  for the parts, at most `arrivalHoldLimit` (50 ms). `CustomProfileView` builds its proxy groups a frame after its
  overview this way; one frame of both took 9 to 15 ms on a phone while the menu it was opened from closed.
- Build no rows ahead while anything moves. A list on a page coming in takes its cache extent from
  `ArrivalCacheExtentMixin` or `ArrivalCacheExtentBuilder`: none until its route settles and no ticker runs, since the
  rows built ahead at the moment the route settles overran a frame of the bar items still fading in.
- Put work off until nothing animates with `whenNothingAnimates` (`prism_ui/lib/route_motion_hold.dart`), never
  with `scheduleTask(..., Priority.idle)`: while a ticker runs, the scheduler posts that task again on every turn of
  the event loop and spins the UI isolate.
- Stop what nobody sees. Polls and tickers follow Background Work in `.agents/architecture.md`.
- Decide on measurements taken at the largest data the app expects, with the `ui-performance` skill. Rebuild, repaint,
  query and capture counts are deterministic and can be pinned in a widget test, as
  `test/widgets/scaffold_repaint_test.dart` and `test/widgets/route_transition_repaint_test.dart` do; `flutter test`
  timings are JIT and only rank variants against each other, so a case near the budget is settled on a 120 Hz phone:
  missed vsyncs from `atrace`, release builds of the base and the change installed in turn, and frame times from a
  profile build to find the cause. A missed vsync before the page moves counts against the one allowed at the start,
  and any after it fails the bar. Accessibility services, which many users run, make every frame that changes a
  route spend 5 to 7 ms on semantics; measure with the phone as it is used. A change that leaves missed vsyncs within
  noise is reverted, however sound its reasoning. No gate checks this section.

## UI Isolate Work

Everything the UI isolate runs synchronously shares a frame with build, layout and paint. Computation may take as long
as it needs anywhere else, so this part is about where work runs, not how much of it there is.

- Work that grows with the user's data (profiles, rules, proxies, groups, dialers, icons, connections) and can take
  more than about 8 ms on the largest data the app expects runs in an isolate, through `compute` or `Isolate.run`.
  Thousands of rules or proxies and hundreds of groups are in that range. `makeRealProfileTask` in
  `lib/common/task.dart` and the backup tasks in `lib/common/backup.dart` are the existing shape.
- Make the algorithm linear or cached first. Work superlinear in that data, such as a walk of the whole graph per
  item, a scan of every group per group, or a list copy per inserted element, is a defect on any isolate; moving it
  only hides the cost until the data outgrows the move.
- Sending data to an isolate copies it on the sending isolate, so hand the task the smallest input it reads. A value
  the UI reads synchronously, such as a sync provider watched in `build`, becomes an async provider with a loading
  state rather than a blocking call.
- drift runs SQL on its own isolate but maps rows into models on the caller's, so a watched query over a large table
  costs the UI isolate on every emission, and any write to that table makes it emit again.
- Bounded work stays where it is: a provider recompute that reuses a cache, a single-item update, a search filter over
  a list sized for scrolling. Moving it costs more than it saves: an isolate is spawned and its input copied on the
  UI isolate, and drift's `computeWithDatabase` over 20,000 rules blocked the UI isolate as long as mapping them in place.
- Reach for Rust when Dart is measurably not enough. If a computation is still too slow for its use once it is linear
  and off the UI isolate, costs too much to copy across isolates, or needs a codec or parser Dart has no solid package
  for, reuse `plugins/rust_api` (`rust/src/api/`, regenerated as `.agents/commands.md` says, tested with `cargo test`)
  before adding a Dart port or a pub package that wraps native code of its own: the library already ships on every
  platform. A Dart version that meets its budget at the largest data stays in Dart, since a bridge call and a crate
  have a cost of their own, and `flutter test` needs the Rust library built to reach it. Data the Core produces and
  already transforms stays in Go.
- An editor document stays in the Rust rope. Open a file for `EditorPage` with `openEditorFile` rather than reading it
  into a string, and read an edited one through `EditorContent`; a profile can be tens of megabytes.
