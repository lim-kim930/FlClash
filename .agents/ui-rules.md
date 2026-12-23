# UI Rules

For any change to a widget, a screen or how one looks. The `ui-work` skill has the conventions of the components,
[surfaces.md](surfaces.md) the colors, and [frame-budget.md](frame-budget.md) what motion, long lists and repaints may
cost.

## Components

The project has no design library: `test/lint/design_package_test.dart` bans `material_ui`, `cupertino_ui` and the SDK's
`material.dart` and `cupertino.dart`, and the lock file holds neither package. Widgets come from
`package:flutter/widgets.dart` and components, the `ThemeData` and the `ColorScheme` from `prism_ui`.

## Corner Radius

Rounded corners are superellipses (continuous corners) everywhere, never circular arcs; when a component offers
both, pick the superellipse. `test/lint/superellipse_corners_test.dart` fails on the circular APIs below in `lib/`. Use
the superellipse API at each layer:

- Shapes: `RoundedSuperellipseBorder` instead of `RoundedRectangleBorder`.
- Clips: `ClipRSuperellipse` instead of `ClipRRect`.
- Container decorations: `ShapeDecoration(shape: RoundedSuperellipseBorder(...))` instead of
  `BoxDecoration(borderRadius: ...)`; borders move to the shape's `side`, and a `Container` with
  `clipBehavior` still clips to the shape path.
- Canvas: `canvas.drawRSuperellipse(RSuperellipse.fromRectAndRadius(...))` instead of `drawRRect`.

Passing `BorderRadius.circular(x)` as the `borderRadius` argument of these APIs is expected — it only
carries the corner magnitude; the rendered geometry stays a superellipse.

Pills are no exception. `StadiumBorder` joins its round caps to the straight sides with a curvature jump, while
`AppShape.full`, a superellipse at full radius, blends them, and on a square it renders the exact circle, so it serves
circles too. The buttons of `prism_ui/lib/common_button.dart` default to `AppShape.full`, and `ButtonTheme.merge`
keeps what the ambient theme sets. `CircleBorder` and `BoxShape.circle` are fine for something that is always square.

APIs that accept only a `Radius` keep circular corners; supply the superellipse with an enclosing clip or shape where it
shows.

## Typography

Text sizes follow Apple's iOS Dynamic Type scale at its default size, on every platform. `AppTextStyle` in
`prism_ui/lib/typography.dart` holds its eleven styles, `largeTitle` to `caption2`, with Apple's leading and weights, plus two
steps the scale lacks: `display` for a dashboard figure and `pageTitle` for an app bar. Take one with
`AppTextStyle.body.of(context)`, pass `emphasized: true` for the scale's emphasized weight (bold for the titles,
semibold for the rest), and change color or family with `copyWith`; a weight is either regular or emphasized. Text
sized to the shape it marks, such as a letter scaled to its icon, comes from `AppTextStyle.custom`. The dashboard's
roles (`DashboardText` in `lib/views/dashboard/style.dart`) are built on the same types.

App bar titles sit at the leading edge in `pageTitle` on a root page and on any desktop page, at the leading edge in
`headline` on a pushed page in the mobile view, and in the bar's centre in `headline` on a bottom sheet. A title widget,
such as the editor's name field, stays at the leading edge. Past a back button a title keeps the bar's action inset
clear of the button on either side.

`test/lint/typography_test.dart` fails on `textTheme` anywhere in `lib/` or `prism_ui` but `typography.dart`, and on `fontSize:` or
`fontWeight:` in the app, except in the code editor, whose text follows the editor font-size setting.

## Text Field Suggestions

On Android, Flutter maps `enableSuggestions: false` to the visible-password input type, not only to "no suggestions"
(`TextInputPlugin.inputTypeFromTextInputType` in the engine). Input methods then treat the field as a password: no
clipboard panel, no Chinese layouts, and on some systems a secure keyboard. With the app's clipboard permission denied,
that leaves no way to paste a link at all. Only the secret fields, `SecretTextFormField` and `FormRowSecretTextField`,
ask for a password keyboard; a link, key, rule or regex field that should not be corrected sets `autocorrect: false`
alone. `test/lint/text_field_suggestions_test.dart` fails on `enableSuggestions: false` or
`TextInputType.visiblePassword` anywhere else in `lib/`.

## Text Selection Menu

Selected text opens `TextSelectionMenu`, never the toolbar Flutter draws per platform; `TextField`, `TextFormField`,
`SelectableText` and `SelectionArea` default to it (`prism_ui/lib/text_selection_menu.dart`). By touch that is
`EditMenuRoute` (`prism_ui/lib/edit_menu.dart`), iOS 27's capsule of labels beside the selection, unfolding from
a chevron into a card when they do not fit; by pointer it is a `PopupMenu`. The editor opens the same two. The menu
keeps to cut, copy, paste, select and select all, and offers select all whenever some text is left unselected, which
iOS drops. Handles, selection color, caret and `TextLoupe` follow the same measurements. Gestures stay each platform's
own: a long press on Android selects a word.

## Bottom Inset

`Scaffold` runs its body under the system bar at the foot of the window, as Android's edge-to-edge guidance
asks, and only the end of the content clears it. A three-button bar is no exception: `ThemeManager` leaves it
Android's translucent scrim (`systemNavigationBarContrastEnforced`). Telling the two apart by the side back-swipe
zones Flutter reports reserved a gesture handle again on a real phone, so no page asks which bar it has. A scroll view
ends, and anything fixed at the foot of a body stands, `context.bottomInset` above the edge: `BottomInsetScope` (the
home dock, a docked search) plus the system bar `MediaQuery` still carries. The home shell takes the system bar out of
`MediaQuery` for its tabs because the dock's inset already counts it. A bare `BottomInsetScope.of` leaves the system
bar out, so code outside `prism_ui` never reads it. The scaffold adds its docked search to the scope around its body, so a page with a `searchState` reads
`context.bottomInset` below the scaffold, inside `body: Builder(builder: (context) => ...)`; read with the context the
scaffold is built from, it leaves the end of the content under the search field.
`test/lint/scaffold_bottom_inset_test.dart` enforces both by scanning `lib/`.

## Reorderable Lists

Every reorderable list builds its drag proxy with `commonProxyDecorator`, which tells `DecorationListItem` it is lifted:
the row drops its separator and rounds from its corners in the run to a card of its own as it lifts, and back as it
drops. A list without it lifts a middle row with square edges. `test/lint/reorder_proxy_decorator_test.dart` enforces
this by scanning `lib/`.

## Tooltips

An `IconButton` whose icon is an icon needs a `tooltip`. It is the button's only accessible name — without it TalkBack and
VoiceOver announce nothing and the desktop build shows no hover hint. `test/lint/icon_button_tooltip_test.dart` enforces
it and skips one shape: an `icon:` holding a `Text`, which is already a visible label. Reuse an existing string before
adding one; a label that depends on state goes on the button
inside the `ValueListenableBuilder`, not outside it, or the tooltip cannot follow the icon. A row of window buttons hidden
behind `system.isMacOS` is unreachable from a macOS test host, so extract it — `WindowHeaderActions` is the pattern.

A tooltip needs an `Overlay` ancestor at build time, not at hover time: `RawTooltip` builds an `OverlayPortal`, so a
button whose `tooltip` has nowhere to go throws "No Overlay widget found" and takes its whole subtree down with it.
Everything `buildManagerStack` wraps around `PrismApp.builder`'s child sits *above* the app Navigator and therefore
above the only Overlay in the tree. A manager that renders a tooltip — `WindowHeaderLayout` and its caption buttons are
the case that broke Windows while macOS, which renders a bare title there, stayed clean — hosts its own with
`Overlay.wrap`, spanning the window so the tooltip is not clipped to the widget that owns it. A test only reproduces this
by mirroring that topology: build the widget from the app's `builder`, never from `home:`.

## Platform-Dependent Layout

A platform decision that drives layout takes `isDesktop`/`isMacOS` as parameters and reads `system` only at the call site,
so every platform's outcome is reachable from one host. `getWindowHeaderHeight` and `showsWindowHeader` in
`lib/common/layout.dart` own the window header rule for both `WindowHeaderContainer` and `overlayTopOffset` — they must
agree, or the content is offset by a header that is not there. `WindowHeaderBar` takes its height and slots as arguments,
which is what lets `test/manager/window_header_test.dart` measure the Windows caption bar on a macOS host.

A `Stack` under loose constraints sizes to its non-positioned children, and falls back to `constraints.biggest` only when
it has none — so a bar that fills the window must keep every slot positioned. One non-positioned child is enough to
collapse `WindowHeaderBar` to that child's width: the macOS title did exactly that, leaving the app name over the traffic
lights and the raw window painted black beside it, while Windows, whose slots are all positioned, stayed correct.
`WindowHeaderLayout` positions the header across the top for the same reason, and the macOS group asserts the bar's
width, not just its height — a height-only assertion cannot see this.

The same seam carries the two other places a platform decision changed what was built: `AppTray` holds `isMacOS`/
`isWindows` as state — `AppTray()` fills them from `system`, `AppTray.forPlatform` is the test seam — and `OnDemandView`
takes nullable `isAndroid`/`isMacOS` that fall back to the host. Every test names the platform it means, because
`debugDefaultTargetPlatformOverride` does not move `system` and a suite that leaves it to the host asserts the macOS
shape on a developer machine and the Linux one on CI. `WindowHeaderContainer` builds the caption buttons on every
non-macOS host, so a test mounting it needs `TestApp` for `AppLocalizations` and an installed `FakeDesktopWindow`
(`test/helpers/fake_desktop_window.dart`).

## State And Disposal

A field that constructs its own `ValueNotifier`, `TextEditingController`, `ScrollController`, `FocusNode`, `TabController`,
`PageController`, `AnimationController` or `StreamController` must be released in the same file.
`test/lint/disposable_field_test.dart` enforces this by scanning `lib/`, because no lint covers it: `close_sinks` only sees
sinks, and nothing in the standard set tracks `ChangeNotifier` disposal. A field that genuinely outlives its owner goes in
that test's `_allowed` set with the reason, not left bare. Controllers received as widget parameters belong to the caller
and are out of scope.

A `State.dispose()` override must not await before `super.dispose()`. `StatefulElement.unmount` calls `dispose()` and then
immediately asserts that `super.dispose()` already ran, so an `await` defers the call past the assert and every teardown
throws "`…State.dispose failed to call super.dispose.`" in debug and profile builds. Declare the override as `void
dispose()` and hand async teardown to `unawaited(...)`; `Future<void> dispose() async` compiles and is the shape that
invites the bug.

For async widgets, put visual cleanup in `finally` when the action may throw.
