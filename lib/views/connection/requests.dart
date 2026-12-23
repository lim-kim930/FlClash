import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/features/connection/connection_sort.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'connection_poller.dart';
import 'requests_detail_pane.dart';

export 'requests_detail_pane.dart' show RequestsSegment;

/// Every connection of this run, open or closed, newest first, and in a
/// segment of their own the DNS queries. The log the Core's events keep is
/// shown as it changes; polling the open connections adds their speeds and
/// settles what the events missed.
class RequestsView extends ConsumerStatefulWidget {
  final ScrollController? scrollController;
  final RequestsSegment segment;
  final ConnectionStatus status;
  final Future<List<TrackerInfo>> Function()? connectionsReader;
  final Future<List<int>> Function(RecordSortInput)? sortIndexes;

  const RequestsView({
    super.key,
    this.scrollController,
    this.segment = RequestsSegment.connections,
    this.status = ConnectionStatus.all,
    @visibleForTesting this.connectionsReader,
    @visibleForTesting this.sortIndexes,
  });

  @override
  ConsumerState<RequestsView> createState() => _RequestsViewState();
}

class _RequestsViewState extends ConsumerState<RequestsView>
    with
        WidgetsBindingObserver,
        ActivePollingMixin<RequestsView>,
        RouteMotionHoldMixin<RequestsView> {
  final _rows = ConnectionRows();
  late final _sorter = ConnectionSorter(
    source: _rows,
    sortIndexes: widget.sortIndexes,
  );
  var _sortQueued = false;
  var _query = '';
  var _rowsQuery = '';
  final _filters = connectionFilters();
  final _selected = ValueNotifier<String?>(null);
  late var _segment = widget.segment;

  /// Each segment shown so far, kept as it was left while another shows.
  final _bodies = <RequestsSegment, Widget>{};
  final _kept = <RequestsSegment, Offstage>{};
  final _scrollControllers = <RequestsSegment, ScrollController>{};

  /// Hidden segments that missed a change, brought up to date when shown.
  final _behind = <RequestsSegment>{};
  final _dnsFeed = DnsQueryFeed();
  final _dnsFilters = dnsFilters();
  final _dnsSelected = ValueNotifier<DnsQuery?>(null);
  List<DnsQuery>? _dnsOffered;

  BuildContext? _sheet;

  /// Whether the detail stands beside the list rather than in a sheet.
  var _split = false;
  late final _menuActions = TrackerMenuActions(
    close: _closeConnection,
    onlyApp: _onlyApp,
    hideHost: _hideHost,
  );
  final _poller = ConnectionPoller();

  CoreController get _core => ref.read(coreHandlerProvider);

  /// The dashboard's sheet can show over this page, each refreshing its own.
  late final _refreshTag = (FunctionTag.requests, this);
  late final _dnsRefreshTag = (FunctionTag.dnsQueries, this);

  @override
  void initState() {
    super.initState();
    _rows
      ..addListener(_offerCounts)
      ..addListener(_dropGone)
      ..addListener(_refreshSort);
    _rows.traffic.addListener(_refreshSort);
    _dnsFeed.addListener(_offerDns);
    _follow();
    _filters
      ..status = widget.status
      ..addListener(_showWhere);
    ref.listenManual(requestsProvider.select((state) => state.revision), (
      _,
      _,
    ) {
      _dropGone();
      _scheduleRefresh();
    });
    _setDnsQueries(ref.read(dnsQueriesProvider).list);
    ref.listenManual(dnsQueriesProvider.select((state) => state.revision), (
      _,
      _,
    ) {
      throttler.call(_dnsRefreshTag, () {
        if (!mounted) {
          return;
        }
        updateWhenRouteSettled(
          () => _setDnsQueries(ref.read(dnsQueriesProvider).list),
        );
      }, duration: renderThrottleDuration);
    });
  }

  void _followDns() {
    _dnsFeed.following = true;
    _setDnsQueries(ref.read(dnsQueriesProvider).list);
  }

  void _setDnsQueries(List<DnsQuery> dnsQueries) {
    if (_segment != RequestsSegment.dns) {
      _behind.add(RequestsSegment.dns);
      return;
    }
    _dnsFeed.offer(dnsQueries);
  }

  void _offerDns() {
    final shown = _dnsFeed.items;
    if (identical(shown, _dnsOffered)) {
      return;
    }
    _dnsOffered = shown;
    _dnsFilters.offer(shown);
    final selected = _dnsSelected.value;
    if (selected != null && !shown.any((query) => identical(query, selected))) {
      _dnsSelected.value = null;
    }
  }

  @override
  void dispose() {
    throttler.cancel(_refreshTag);
    throttler.cancel(_dnsRefreshTag);
    for (final controller in _scrollControllers.values) {
      if (controller != widget.scrollController) {
        controller.dispose();
      }
    }
    _sorter.dispose();
    _rows.dispose();
    _filters.dispose();
    _selected.dispose();
    _dnsFeed.dispose();
    _dnsFilters.dispose();
    _dnsSelected.dispose();
    super.dispose();
  }

  @override
  Duration get pollInterval => const Duration(seconds: 1);

  @override
  Future<void> poll(PollGuard isCurrent) => _readConnections();

  Future<void> _readConnections() => _poller.read(
    ref,
    reader: widget.connectionsReader,
    mounted: () => mounted,
  );

  void _scheduleRefresh() {
    throttler.call(_refreshTag, () {
      if (!mounted) {
        return;
      }
      updateWhenRouteSettled(() {
        if (_segment != RequestsSegment.connections) {
          _behind.add(RequestsSegment.connections);
          return;
        }
        _rows.update(ref.read(requestsProvider));
      });
    }, duration: renderThrottleDuration);
  }

  void _follow() => _rows.follow(ref.read(requestsProvider));

  void _refreshSort() {
    if (_sortQueued || _sorter.choice.value == null) return;
    _sortQueued = true;
    scheduleMicrotask(() {
      _sortQueued = false;
      if (!mounted) return;
      unawaited(
        globalState.safeRun(
          _sorter.refresh,
          title: currentAppLocalizations.sort,
        ),
      );
    });
  }

  void _setSort(RecordSort? sort) {
    unawaited(
      globalState.safeRun(
        () => _sorter.setSort(sort),
        title: currentAppLocalizations.sort,
      ),
    );
  }

  void _offerCounts() => _filters.offerCounts(_rows.counts, () => _rows.held);

  void _showWhere() {
    _rowsQuery = _query;
    final searched = trackerInfoQueryMatcher(_query);
    final filtered = _filters.shows;
    _rows.showWhere(
      searched == null
          ? filtered
          : filtered == null
          ? searched
          : (trackerInfo) => searched(trackerInfo) && filtered(trackerInfo),
      repeatKeyOf: _filters.mergesRepeats ? trackerRepeatKeyOf : null,
    );
  }

  Future<void> _close(Future<void> Function() close) async {
    await globalState.safeRun(close, title: 'close connections');
    if (mounted) {
      await _readConnections();
    }
    if (mounted) {
      _scheduleRefresh();
    }
  }

  String get _detailTitle => _detailTitleOf(context);

  String _detailTitleOf(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return appLocalizations.details(appLocalizations.connection);
  }

  void _setSegment(RequestsSegment segment) {
    if (segment == _segment) {
      return;
    }
    setState(() => _segment = segment);
    _searchShown();
    if (!_behind.remove(segment)) {
      return;
    }
    switch (segment) {
      case RequestsSegment.connections:
        _rows.catchUp(ref.read(requestsProvider));
      case RequestsSegment.dns:
        _setDnsQueries(ref.read(dnsQueriesProvider).list);
    }
  }

  void _openConnection(TrackerInfo trackerInfo) {
    _setSegment(RequestsSegment.connections);
    _selected.value = trackerInfo.id;
  }

  void _search(String query) {
    _query = query;
    _searchShown();
  }

  /// A hidden segment takes the search when shown.
  void _searchShown() {
    switch (_segment) {
      case RequestsSegment.connections:
        if (_rowsQuery != _query) {
          _showWhere();
        }
      case RequestsSegment.dns:
        _dnsFeed.search(_query);
    }
  }

  void _selectDns(DnsQuery dnsQuery) {
    if (ViewScope.isMobileOf(context, listen: false)) {
      showDnsQueryDetail(context, dnsQuery);
      return;
    }
    _dnsSelected.value = _split && identical(_dnsSelected.value, dnsQuery)
        ? null
        : dnsQuery;
    _showSelected();
  }

  void _showSelected() {
    if (!_split && _sheet == null) {
      _openSheet();
    }
  }

  Future<void> _clearDnsCache() async {
    final appLocalizations = context.appLocalizations;
    var cleared = false;
    try {
      await _core.clearDnsCache();
      cleared = true;
    } catch (error) {
      commonPrint.log(
        'clearDnsCache error: $error',
        logLevel: coreFailureLogLevel(error),
      );
    }
    if (!mounted) {
      return;
    }
    dialogs.showBanner(
      cleared
          ? appLocalizations.dnsCacheCleared
          : appLocalizations.clearDnsCacheFailed,
      level: cleared ? BannerLevel.success : BannerLevel.error,
    );
  }

  /// Beside the list, choosing the selected row again empties the pane.
  void _select(TrackerInfo trackerInfo) {
    if (_split && _selected.value == trackerInfo.id) {
      _selected.value = null;
      return;
    }
    _selected.value = trackerInfo.id;
    _showSelected();
  }

  /// The selection of the segment shown, which closing the sheet drops.
  Future<void> _openSheet() async {
    final segment = _segment;
    final dnsQuery = _dnsSelected.value;
    await showNestedSheet<void>(
      context,
      builder: (context) {
        _sheet = context;
        return switch (segment) {
          RequestsSegment.connections => TrackerMenuScope(
            actions: _menuActions,
            child: TrackerClock(
              child: TrackerInfoDetailSheet(
                selected: _selected,
                rows: _rows,
                title: _detailTitle,
              ),
            ),
          ),
          RequestsSegment.dns => DnsQueryDetailSheet(dnsQuery: dnsQuery!),
        };
      },
    );
    _sheet = null;
    if (mounted && !_split) {
      _dropSelectionsBut(null);
    }
  }

  void _dropSelectionsBut(RequestsSegment? kept) {
    if (kept != RequestsSegment.connections) {
      _selected.value = null;
    }
    if (kept != RequestsSegment.dns) {
      _dnsSelected.value = null;
    }
  }

  bool get _hasSelection => switch (_segment) {
    RequestsSegment.connections => _selected.value != null,
    RequestsSegment.dns => _dnsSelected.value != null,
  };

  void _closeSheet() {
    final sheet = _sheet;
    if (sheet != null && sheet.mounted) {
      SheetProvider.of(sheet)?.nestedNavigatorPop?.call();
    }
  }

  /// A filtered-out connection stays selected, as the log or the rows still
  /// hold it.
  void _dropGone() {
    final id = _selected.value;
    if (id != null && _infoOf(id) == null) {
      _selected.value = null;
      _closeSheet();
    }
  }

  TrackerInfo? _infoOf(String id) =>
      ref.read(requestsProvider)[id] ?? _rows.heldInfoOf(id);

  void _onlyApp(TrackerInfo trackerInfo) {
    _filters.only(RecordFacetKind.app, trackerInfo.metadata.process);
  }

  void _hideHost(TrackerInfo trackerInfo) {
    final host = trackerInfo.metadata.host;
    _filters.addCondition(
      ConnectionCondition(
        ConnectionField.host,
        host.isNotEmpty ? host : trackerInfo.title,
        excludes: true,
      ),
    );
  }

  Future<void> _closeConnection(TrackerInfo trackerInfo) =>
      _close(() => _core.closeConnection(trackerInfo.id));

  Future<void> _closeActiveConnections() async {
    final count = ref.read(requestsProvider).activeCount;
    if (count == 0) {
      return;
    }
    final appLocalizations = context.appLocalizations;
    final confirmed = await dialogs.showMessage(
      title: appLocalizations.closeActiveConnections,
      message: TextSpan(
        text: appLocalizations.closeActiveConnectionsTip(count),
      ),
      confirmText: appLocalizations.close,
      destructive: true,
    );
    if (confirmed == true && mounted) {
      await _close(_core.closeConnections);
    }
  }

  List<PopupMenuItem> _buildMenuItems({
    required bool hasActive,
    required bool hasHistory,
  }) {
    final appLocalizations = context.appLocalizations;
    return switch (_segment) {
      RequestsSegment.connections => [
        PopupMenuItem(
          label: appLocalizations.closeActiveConnections,
          danger: true,
          onPressed: hasActive ? _closeActiveConnections : null,
        ),
        PopupMenuItem(
          glyph: AppGlyphs.clearAll,
          label: appLocalizations.clearRequests,
          onPressed: hasHistory
              ? () {
                  ref.read(requestsProvider.notifier).clear();
                  _follow();
                }
              : null,
        ),
        ..._sortMenuItems(),
      ],
      RequestsSegment.dns => [
        PopupMenuItem(
          label: appLocalizations.clearDnsCache,
          onPressed: _clearDnsCache,
        ),
        PopupMenuItem(
          glyph: AppGlyphs.clearAll,
          label: appLocalizations.clearDnsQueries,
          onPressed: () {
            final notifier = ref.read(dnsQueriesProvider.notifier);
            notifier.value = notifier.value.cleared();
            _dnsFeed.clear();
          },
        ),
      ],
    };
  }

  List<PopupMenuItem> _sortMenuItems() {
    final l = context.appLocalizations;
    final sort = _sorter.choice.value;
    final columns = [
      ('start', l.creationTime, true),
      ('downloadSpeed', l.downloadSpeed, true),
      ('uploadSpeed', l.uploadSpeed, true),
      ('download', l.download, true),
      ('upload', l.upload, true),
      ('traffic', l.traffic, true),
      ('host', l.host, false),
      ('process', l.process, false),
      ('network', l.networkType, false),
      ('rule', l.rule, false),
      ('exit', l.outboundExit, false),
      ('duration', l.duration, true),
    ];
    return [
      PopupMenuItem(
        glyph: AppGlyphs.sort,
        label: l.sortBy,
        section: const PopupMenuSection(),
        subtitle: sort == null
            ? l.defaultText
            : columns.firstWhere((column) => column.$1 == sort.columnId).$2,
        subItems: [
          PopupMenuItem(
            label: l.defaultText,
            checked: sort == null,
            onPressed: () => _setSort(null),
          ),
          for (final (id, label, descendingFirst) in columns)
            PopupMenuItem(
              label: label,
              checked: sort?.columnId == id,
              onPressed: () => _setSort((
                columnId: id,
                descending: sort?.descending ?? descendingFirst,
              )),
            ),
        ],
      ),
      if (sort != null)
        PopupMenuItem(
          glyph: sort.descending ? AppGlyphs.arrowDown : AppGlyphs.arrowUp,
          label: l.sortDirection,
          subtitle: sort.descending ? l.sortDesc : l.sortAsc,
          subItems: [
            for (final descending in [false, true])
              PopupMenuItem(
                label: descending ? l.sortDesc : l.sortAsc,
                checked: sort.descending == descending,
                onPressed: () =>
                    _setSort((columnId: sort.columnId, descending: descending)),
              ),
          ],
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final hasActive = ref.watch(
      requestsProvider.select((log) => log.activeCount > 0),
    );
    final hasHistory = ref.watch(
      requestsProvider.select((log) => log.length > log.activeCount),
    );
    final body = Stack(
      fit: StackFit.passthrough,
      children: [
        for (final segment in RequestsSegment.values)
          if (segment == _segment || _bodies.containsKey(segment))
            _keptSegment(segment),
      ],
    );
    final mobile = ViewScope.isMobileOf(context);
    return TrackerMenuScope(
      actions: _menuActions,
      child: TrackerClock(
        child: WidthBuilder(
          builder: (context, width) {
            final split = !mobile && width >= _splitMinWidth;
            if (split != _split) {
              _split = split;
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => _settleDetail(),
              );
            }
            return _buildPage(
              body,
              split: split,
              hasActive: hasActive,
              hasHistory: hasHistory,
            );
          },
        ),
      ),
    );
  }

  /// A hidden segment's list keeps its place and does no work: its clock
  /// stops and the changes it misses wait for it to show.
  Widget _keptSegment(RequestsSegment segment) {
    final shown = segment == _segment;
    if (_kept[segment] case final kept? when kept.offstage != shown) {
      return kept;
    }
    return _kept[segment] = Offstage(
      key: ValueKey(segment),
      offstage: !shown,
      child: ExcludeFocus(
        excluding: !shown,
        child: TickerMode(
          enabled: shown,
          child: _bodies[segment] ??= _buildSegment(segment),
        ),
      ),
    );
  }

  Widget _buildSegment(RequestsSegment segment) {
    final scrollController = _scrollControllers[segment] =
        segment == widget.segment
        ? widget.scrollController ?? sheetScrollController(context)
        : sheetScrollController(context);
    return switch (segment) {
      RequestsSegment.connections => TrackerClock(
        child: RecordFilterScope(
          onFilter: _filters.add,
          child: ListenableBuilder(
            listenable: Listenable.merge([_rows, _sorter]),
            builder: (context, _) => _buildBody(context, scrollController),
          ),
        ),
      ),
      RequestsSegment.dns => DnsQueryList(
        feed: _dnsFeed,
        filters: _dnsFilters,
        scrollController: scrollController,
        selected: _dnsSelected,
        onSelect: _selectDns,
        onFollow: _followDns,
      ),
    };
  }

  /// The selection moves between the sheet and the pane as the page's width
  /// crosses where the pane fits.
  void _settleDetail() {
    if (!mounted) {
      return;
    }
    if (_split) {
      _closeSheet();
      return;
    }
    _dropSelectionsBut(_segment);
    if (_hasSelection && _sheet == null) {
      _openSheet();
    }
  }

  Widget _buildPage(
    Widget body, {
    required bool split,
    required bool hasActive,
    required bool hasHistory,
  }) {
    final mobile = ViewScope.isMobileOf(context);
    final list = mobile
        ? body
        : TrackerSelection(selected: _selected, onSelect: _select, child: body);
    final header = _buildHeader();
    return ListenableBuilder(
      listenable: Listenable.merge([_sorter.choice, _sorter.changing]),
      builder: (context, _) => Scaffold(
        isLoading: _sorter.changing.value,
        title: PageLabel.requests.label,
        searchState: AppBarSearchState(onSearch: _search),
        header: split ? null : header,
        menuItems: _buildMenuItems(
          hasActive: hasActive,
          hasHistory: hasHistory,
        ),
        body: split ? _buildSplit(header, list) : list,
      ),
    );
  }

  /// The bar spans both panes; the list keeps its header to itself, and the
  /// pane beside it starts level with the header.
  Widget _buildSplit(Widget header, Widget list) {
    return Builder(
      builder: (context) {
        final barInset = MediaQuery.paddingOf(context).top;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: _listWidth,
              child: Padding(
                padding: EdgeInsets.only(top: barInset),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    Expanded(
                      child: MediaQuery.removePadding(
                        context: context,
                        removeTop: true,
                        child: FloatingBarScope(
                          inset: 0,
                          child: TopInsetScope(inset: 0, child: list),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: RequestsDetailPane(
                segment: _segment,
                selected: _selected,
                rows: _rows,
                dnsSelected: _dnsSelected,
                detailTitle: _detailTitle,
                top: _headerTop,
                onOpenConnection: _openConnection,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.only(top: _headerTop, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: context.listInsets.margin,
            ),
            child: ConnectedButtonBar<RequestsSegment>(
              segments: [
                (
                  RequestsSegment.connections,
                  context.appLocalizations.connections,
                ),
                (RequestsSegment.dns, 'DNS'),
              ],
              value: _segment,
              onChanged: _setSegment,
            ),
          ),
          switch (_segment) {
            RequestsSegment.connections => ConditionFilterRow(
              controller: _filters,
            ),
            RequestsSegment.dns => ConditionFilterRow(controller: _dnsFilters),
          },
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, ScrollController scrollController) {
    final appLocalizations = context.appLocalizations;
    return TrackerRepeats(
      counts: _rows.repeats,
      child: RecordFeedView<String>(
        rows: _sorter.rows,
        isEmpty: _rows.shownCount == 0,
        isSearching:
            SearchQuery(_query).isNotEmpty || _filters.narrowsPastStatus,
        nullStatus: NullStatus(
          label: _filters.status.emptyLabel(appLocalizations),
          illustration: NullStatusIllustration.connections,
        ),
        controller: scrollController,
        timeAt: (fraction) => _sorter.atFraction(fraction)?.start,
        following: _rows.following,
        onStopFollowing: () => _rows.following = false,
        onFollow: _follow,
        onHover: (hovered) {
          _rows.hovered = hovered;
          if (!hovered) _refreshSort();
        },
        itemBuilder: trackerInfoRows(
          _rows,
          detailTitle: _detailTitleOf(context),
          onClose: _closeConnection,
        ),
        addAutomaticKeepAlives: false,
      ),
    );
  }
}

const _listWidth = 392.0;
const _headerTop = 4.0;
final _splitMinWidth = _listWidth + RequestsDetailPane.minWidth;
