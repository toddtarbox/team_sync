import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:team_sync/core/services/database_service.dart';
import 'package:team_sync/features/data_import/models/import_models.dart';
import 'package:team_sync/features/data_import/services/bound_auth_service.dart';
import 'package:team_sync/features/data_import/services/bound_game_stats_importer_service.dart';
import 'package:team_sync/features/data_import/services/bound_roster_importer_service.dart';
import 'package:team_sync/features/data_import/services/bound_schedule_importer_service.dart';
import 'package:team_sync/features/data_import/services/bound_stats_importer_service.dart';
import 'package:team_sync/features/data_import/services/data_importer_service.dart';
import 'package:team_sync/features/games/models/game.dart';
import 'package:team_sync/features/seasons/models/season.dart';
import 'package:webview_flutter/webview_flutter.dart';

class BoundImportDialog extends StatefulWidget {
  final int teamId;
  final int seasonId;
  final String? seasonYear; // e.g., '2026-27'

  const BoundImportDialog({
    super.key,
    required this.teamId,
    required this.seasonId,
    this.seasonYear,
  });

  @override
  State<BoundImportDialog> createState() => _BoundImportDialogState();
}

class _BoundImportDialogState extends State<BoundImportDialog> {
  final _urlController = TextEditingController();
  final _scheduleImporter = BoundScheduleImporterService();
  final _rosterImporter = BoundRosterImporterService();
  final _statsImporter = BoundStatsImporterService();
  final _gameStatsImporter = BoundGameStatsImporterService();

  final _dataImporter = DataImporterService();
  final _boundAuth = BoundAuthService.instance;

  // Default URL for convenience (current 2026-27 season)
  static const _defaultUrl =
      'https://www.gobound.com/ia/ihsaa/boysbasketball/2026-27/stalbert/v/roster';

  static const _safariUserAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15';

  WebViewController? _webViewController;
  Completer<void>? _pageLoadCompleter;
  bool _isPageLoading = true;
  String _currentBrowserUrl = _defaultUrl;

  bool _isImporting = false;
  String _statusMessage = '';

  // Season Selection
  List<Season> _seasons = [];
  late int _selectedSeasonId;
  String? _seasonYear;

  // Results
  List<ImportRow>? _rosterRows;
  List<ImportRow>? _scheduleRows;

  ImportResult? _rosterResult;
  ImportResult? _scheduleResult;
  ImportResult? _seasonStatsResult;
  int _importedBoxScoresCount = 0;

  String? get _appUserEmail => FirebaseAuth.instance.currentUser?.email;

  @override
  void initState() {
    super.initState();
    _urlController.text = _defaultUrl;
    _selectedSeasonId = widget.seasonId;
    _seasonYear = widget.seasonYear;
    _initBrowser();
    _loadSeasons();
  }

  Future<void> _initBrowser() async {
    await _boundAuth.init();
    if (kIsWeb) {
      if (mounted) {
        setState(() => _isPageLoading = false);
      }
      return;
    }

    final controller = WebViewController();
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setUserAgent(_safariUserAgent);

    await controller.setNavigationDelegate(
      NavigationDelegate(
        onNavigationRequest: (request) {
          // When Bound redirects to Google OAuth, replace forced prompt=login
          // with prompt=select_account and pass the user's TeamSync Google email.
          if (request.url.startsWith('https://accounts.google.com/o/oauth2/') &&
              request.url.contains('prompt=login')) {
            var updatedUrl = request.url.replaceFirst(
              'prompt=login',
              'prompt=select_account',
            );
            final hintEmail = _appUserEmail;
            if (hintEmail != null &&
                hintEmail.isNotEmpty &&
                !updatedUrl.contains('login_hint=')) {
              updatedUrl =
                  '$updatedUrl&login_hint=${Uri.encodeComponent(hintEmail)}';
            }
            controller.loadRequest(Uri.parse(updatedUrl));
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
        onPageStarted: (url) {
          if (mounted) {
            setState(() {
              _isPageLoading = true;
              _currentBrowserUrl = url;
              _urlController.text = url;
            });
          }
        },
        onPageFinished: (url) {
          if (mounted) {
            setState(() {
              _isPageLoading = false;
              _currentBrowserUrl = url;
              _urlController.text = url;
            });
          }
          if (url.contains('gobound.com') &&
              !url.contains('login.gobound.com')) {
            _boundAuth.registerAuthenticatedWebView(
              controller,
              label: _appUserEmail ?? 'Browser Session',
            );
          }
          if (_pageLoadCompleter != null && !_pageLoadCompleter!.isCompleted) {
            _pageLoadCompleter!.complete();
          }
        },
        onWebResourceError: (err) {
          if (err.isForMainFrame == true) {
            if (mounted) {
              setState(() => _isPageLoading = false);
            }
            if (_pageLoadCompleter != null &&
                !_pageLoadCompleter!.isCompleted) {
              _pageLoadCompleter!.complete();
            }
          }
        },
      ),
    );

    _webViewController = controller;
    await controller.loadRequest(Uri.parse(_defaultUrl));
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _loadSeasons() async {
    try {
      final seasons = await Season.fromTeamId(widget.teamId);
      if (mounted) {
        setState(() {
          _seasons = seasons;
          if (_selectedSeasonId == -1 && _seasons.isNotEmpty) {
            _selectedSeasonId = _seasons.first.id;
            _seasonYear = _seasons.first.name;
          }
        });
      }
    } catch (e) {
      debugPrint('Error loading seasons: $e');
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    _dataImporter.dispose();
    super.dispose();
  }

  Future<void> _navigateToUrl(String rawUrl) async {
    var url = rawUrl.trim();
    if (url.isEmpty) return;
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'https://$url';
    }
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    _urlController.text = url;
    await _webViewController?.loadRequest(uri);
  }

  String _deriveTeamBaseUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return rawUrl.trim();
    var path = uri.path;
    if (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    const knownSuffixes = [
      '/schedule',
      '/roster',
      '/stats',
      '/scores',
      '/standings',
      '/news',
    ];
    for (final suffix in knownSuffixes) {
      if (path.toLowerCase().endsWith(suffix)) {
        path = path.substring(0, path.length - suffix.length);
        break;
      }
    }
    return '${uri.scheme}://${uri.host}$path';
  }

  bool get _isOnTeamUrl {
    final uri = Uri.tryParse(_currentBrowserUrl);
    if (uri == null || !uri.host.contains('gobound.com')) return false;
    if (uri.host == 'login.gobound.com') return false;
    if (uri.path.contains('/comps/')) return false;
    return uri.pathSegments.length >= 4;
  }

  /// Wait for the internal browser's current DOM to settle and return its HTML.
  Future<String> _waitForDomAndReadHtml({bool expectTable = true}) async {
    final controller = _webViewController;
    if (controller == null) return '';

    for (int attempt = 0; attempt < 8; attempt++) {
      try {
        final rawHtml = await controller.runJavaScriptReturningResult(
          'document.documentElement.outerHTML',
        );
        final html = BoundAuthService.decodeJsStringResult(rawHtml);

        if (_isBoundSignInPage(html, _currentBrowserUrl)) {
          return html;
        }

        if (!expectTable ||
            html.contains('<table') ||
            html.contains('<TABLE')) {
          return html;
        }
      } catch (e) {
        debugPrint('Error reading WebView HTML (attempt $attempt): $e');
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }

    try {
      final rawHtml = await controller.runJavaScriptReturningResult(
        'document.documentElement.outerHTML',
      );
      return BoundAuthService.decodeJsStringResult(rawHtml);
    } catch (e) {
      debugPrint('Final error reading WebView HTML: $e');
      return '';
    }
  }

  /// Navigate the internal browser to [targetUrl] (if not already there) and read its HTML.
  Future<String> _loadAndReadPageHtml(
    String targetUrl, {
    bool expectTable = true,
  }) async {
    final controller = _webViewController;
    if (controller == null) {
      throw Exception('Internal browser is not available on this platform.');
    }

    final currentLiveUrl = await controller.currentUrl() ?? _currentBrowserUrl;
    final normalizedCurrent = _stripTrailingSlash(currentLiveUrl.split('?').first);
    final normalizedTarget = _stripTrailingSlash(targetUrl.split('?').first);

    if (!_isPageLoading && normalizedCurrent == normalizedTarget) {
      final existingHtml =
          await _waitForDomAndReadHtml(expectTable: expectTable);
      if (existingHtml.isNotEmpty) {
        return existingHtml;
      }
    }

    _pageLoadCompleter = Completer<void>();
    await controller.loadRequest(Uri.parse(targetUrl));
    await _pageLoadCompleter!.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () {},
    );
    await Future<void>.delayed(const Duration(milliseconds: 350));

    return await _waitForDomAndReadHtml(expectTable: expectTable);
  }

  String _stripTrailingSlash(String url) {
    return url.endsWith('/') ? url.substring(0, url.length - 1) : url;
  }

  bool _isBoundSignInPage(String html, String url) {
    return html.contains('Sign in to see past seasons') ||
        url.contains('login.gobound.com') ||
        url.contains('signin-oidc');
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;

    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: Container(
        width: (screenSize.width * 0.92).clamp(600.0, 1040.0),
        height: (screenSize.height * 0.90).clamp(560.0, 860.0),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Header + Target Season Selector
            _buildTopHeader(),
            const SizedBox(height: 10),

            // 2. Browser Navigation & Address Bar
            _buildBrowserToolbar(),
            if (_isPageLoading)
              const LinearProgressIndicator(minHeight: 2)
            else
              const SizedBox(height: 2),

            // 3. Internal Browser View
            Expanded(
              child: Container(
                margin: const EdgeInsets.only(top: 6, bottom: 10),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey[350]!),
                  borderRadius: BorderRadius.circular(8),
                ),
                clipBehavior: Clip.antiAlias,
                child: kIsWeb
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'The internal Bound browser requires the iOS, Android, or macOS app.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : (_webViewController == null
                        ? const Center(child: CircularProgressIndicator())
                        : WebViewWidget(controller: _webViewController!)),
              ),
            ),

            // 4. Status & Import Results Bar
            _buildStatusAndResultsBar(),
            const SizedBox(height: 10),

            // 5. Action Buttons
            _buildBottomActions(),
          ],
        ),
      ),
    );
  }

  Widget _buildTopHeader() {
    return Row(
      children: [
        const Icon(Icons.public, color: Colors.blue),
        const SizedBox(width: 8),
        const Text(
          'Bound Import Browser',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(width: 16),
        if (_seasons.isNotEmpty)
          Expanded(
            child: Row(
              children: [
                const Text(
                  'Target Season:',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 240),
                    child: DropdownButtonFormField<int>(
                      initialValue:
                          _selectedSeasonId == -1 ? null : _selectedSeasonId,
                      isDense: true,
                      decoration: const InputDecoration(
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        border: OutlineInputBorder(),
                      ),
                      items: _seasons.map((s) {
                        return DropdownMenuItem(
                          value: s.id,
                          child: Text(
                            s.name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                        );
                      }).toList(),
                      onChanged: _isImporting
                          ? null
                          : (val) {
                              if (val != null) {
                                setState(() {
                                  _selectedSeasonId = val;
                                  final s = _seasons
                                      .firstWhere((el) => el.id == val);
                                  _seasonYear = s.name;
                                });
                              }
                            },
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          const Spacer(),
        if (_selectedSeasonId != -1)
          TextButton.icon(
            onPressed: _isImporting ? null : _confirmDeleteSeasonData,
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('Delete Season Data'),
            style: TextButton.styleFrom(foregroundColor: Colors.red[700]),
          ),
        IconButton(
          icon: const Icon(Icons.close),
          tooltip: 'Close',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Widget _buildBrowserToolbar() {
    final cleanTeamUrl = _isOnTeamUrl ? _deriveTeamBaseUrl(_currentBrowserUrl) : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              icon: const Icon(Icons.arrow_back, size: 20),
              tooltip: 'Back',
              visualDensity: VisualDensity.compact,
              onPressed: _webViewController == null
                  ? null
                  : () async {
                      if (await _webViewController!.canGoBack()) {
                        await _webViewController!.goBack();
                      }
                    },
            ),
            IconButton(
              icon: const Icon(Icons.arrow_forward, size: 20),
              tooltip: 'Forward',
              visualDensity: VisualDensity.compact,
              onPressed: _webViewController == null
                  ? null
                  : () async {
                      if (await _webViewController!.canGoForward()) {
                        await _webViewController!.goForward();
                      }
                    },
            ),
            IconButton(
              icon: const Icon(Icons.refresh, size: 20),
              tooltip: 'Reload',
              visualDensity: VisualDensity.compact,
              onPressed: _webViewController == null
                  ? null
                  : () => _webViewController!.reload(),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: SizedBox(
                height: 36,
                child: TextField(
                  controller: _urlController,
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'https://www.gobound.com/...',
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.arrow_forward_ios, size: 14),
                      tooltip: 'Go to URL',
                      onPressed: () => _navigateToUrl(_urlController.text),
                    ),
                  ),
                  onSubmitted: _navigateToUrl,
                ),
              ),
            ),
            if (cleanTeamUrl != null) ...[
              const SizedBox(width: 8),
              _buildQuickNavButton('Roster', '$cleanTeamUrl/roster'),
              const SizedBox(width: 4),
              _buildQuickNavButton('Schedule', '$cleanTeamUrl/schedule'),
              const SizedBox(width: 4),
              _buildQuickNavButton('Stats', '$cleanTeamUrl/stats'),
            ],
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Browse to your team on Bound (sign in directly in the page if prompted for past seasons), then click Import.',
          style: TextStyle(fontSize: 12, color: Colors.grey[700]),
        ),
      ],
    );
  }

  Widget _buildQuickNavButton(String label, String targetUrl) {
    final isSelected = _currentBrowserUrl.toLowerCase().contains(
          '/${label.toLowerCase()}',
        );
    return OutlinedButton(
      onPressed: _isImporting ? null : () => _navigateToUrl(targetUrl),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        minimumSize: const Size(0, 32),
        backgroundColor: isSelected ? Colors.blue[50] : null,
        side: BorderSide(
          color: isSelected ? Colors.blue[700]! : Colors.grey[400]!,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          color: isSelected ? Colors.blue[800] : Colors.black87,
        ),
      ),
    );
  }

  Widget _buildStatusAndResultsBar() {
    final hasResults = _rosterResult != null ||
        _scheduleResult != null ||
        _seasonStatsResult != null ||
        _importedBoxScoresCount > 0;

    if (_statusMessage.isEmpty && !hasResults) {
      return const SizedBox.shrink();
    }

    final isError = _statusMessage.startsWith('Error:') ||
        _statusMessage.startsWith('Bound requires sign-in');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isError ? Colors.red[50] : Colors.blueGrey[50],
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isError ? Colors.red[200]! : Colors.blueGrey[200]!,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_statusMessage.isNotEmpty)
            Row(
              children: [
                if (_isImporting) ...[
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                ] else
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Icon(
                      isError ? Icons.warning_amber_rounded : Icons.info_outline,
                      size: 16,
                      color: isError ? Colors.red[700] : Colors.blue[800],
                    ),
                  ),
                Expanded(
                  child: Text(
                    _statusMessage,
                    style: TextStyle(
                      color: isError ? Colors.red[800] : Colors.blueGrey[900],
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          if (hasResults) ...[
            if (_statusMessage.isNotEmpty) const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (_rosterResult != null)
                  _buildCompactResultChip('Roster', _rosterResult!),
                if (_scheduleResult != null)
                  _buildCompactResultChip('Schedule', _scheduleResult!),
                if (_seasonStatsResult != null)
                  _buildCompactResultChip('Season Stats', _seasonStatsResult!),
                if (_importedBoxScoresCount > 0)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    backgroundColor: Colors.green[50],
                    avatar: const Icon(
                      Icons.check_circle,
                      size: 16,
                      color: Colors.green,
                    ),
                    label: Text(
                      'Game Box Scores: $_importedBoxScoresCount imported',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCompactResultChip(String label, ImportResult result) {
    final hasErr = result.errorCount > 0;
    return Chip(
      visualDensity: VisualDensity.compact,
      backgroundColor: hasErr ? Colors.orange[50] : Colors.green[50],
      avatar: Icon(
        hasErr ? Icons.warning : Icons.check_circle,
        size: 16,
        color: hasErr ? Colors.orange : Colors.green,
      ),
      label: Text(
        '$label: ${result.successCount} imported${result.skippedCount > 0 ? ", ${result.skippedCount} skipped" : ""}${result.errorCount > 0 ? ", ${result.errorCount} err" : ""}',
        style: const TextStyle(fontSize: 12),
      ),
    );
  }

  Widget _buildBottomActions() {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        TextButton(
          onPressed: _isImporting
              ? null
              : () {
                  setState(() {
                    _rosterResult = null;
                    _scheduleResult = null;
                    _seasonStatsResult = null;
                    _importedBoxScoresCount = 0;
                    _statusMessage = '';
                  });
                },
          child: const Text('Clear Results'),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _isImporting ? null : _importCurrentPage,
              icon: const Icon(Icons.description_outlined, size: 18),
              label: const Text('Import Current Page'),
              style: OutlinedButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
            ),
            ElevatedButton.icon(
              onPressed: _isImporting ? null : _startUniversalImport,
              icon: _isImporting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(Icons.cloud_download, size: 18),
              label: const Text(
                'Import Everything (Roster, Schedule & Stats)',
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blue[800],
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Reads the contents of whatever page is currently displayed in the internal browser
  /// and imports Roster, Schedule, Season Stats, or Single Game Box Score from it.
  Future<void> _importCurrentPage() async {
    if (_selectedSeasonId == -1) {
      setState(() => _statusMessage = 'Error: Please select a Target Season.');
      return;
    }

    setState(() {
      _isImporting = true;
      _statusMessage = 'Reading current page from browser...';
    });

    try {
      final liveUrl =
          await _webViewController?.currentUrl() ?? _currentBrowserUrl;
      final html = await _waitForDomAndReadHtml(expectTable: true);

      if (html.isEmpty) {
        throw Exception('Could not read page contents from browser.');
      }

      if (_isBoundSignInPage(html, liveUrl)) {
        setState(() {
          _statusMessage =
              'Bound requires sign-in for this page. Please sign in inside the browser above, then click Import again.';
        });
        return;
      }

      final lowerUrl = liveUrl.toLowerCase();
      int importedSections = 0;

      // Case 1: Single Game Box Score page (/comps/...)
      if (lowerUrl.contains('/comps/')) {
        final importedGameEvents =
            await _importSingleGameBoxScoreFromHtml(liveUrl, html);
        if (importedGameEvents > 0) {
          importedSections++;
        }
      }

      // Case 2: Roster page (or general page containing roster table)
      if (lowerUrl.contains('/roster') || importedSections == 0) {
        final rosterRows = _rosterImporter.parseRosterHtml(
          html: html,
          teamId: widget.teamId,
          seasonId: _selectedSeasonId,
        );
        if (rosterRows.isNotEmpty) {
          setState(() => _statusMessage =
              'Importing ${rosterRows.length} players from current page...');
          _rosterResult = await _dataImporter.importData(
            rows: rosterRows,
            fileName: 'Bound Browser Roster',
            entityType: 'Player',
          );
          importedSections++;
        }
      }

      // Case 3: Schedule page (or general page containing schedule table)
      if (lowerUrl.contains('/schedule') || importedSections == 0) {
        final scheduleRows = _scheduleImporter.parseScheduleHtml(
          html: html,
          seasonId: _selectedSeasonId,
          homeTeamId: widget.teamId,
          seasonYear: _seasonYear ?? widget.seasonYear,
        );
        if (scheduleRows.isNotEmpty) {
          await _processAndImportScheduleRows(scheduleRows);
          importedSections++;
        }
      }

      // Case 4: Team Season Stats page (/stats)
      if ((lowerUrl.contains('/stats') && !lowerUrl.contains('/comps/')) ||
          importedSections == 0) {
        final statsRows = _statsImporter.parseStatsHtml(
          html: html,
          teamId: widget.teamId,
          seasonId: _selectedSeasonId,
        );
        if (statsRows.isNotEmpty) {
          setState(() => _statusMessage =
              'Importing ${statsRows.length} player season stats...');
          _seasonStatsResult = await _dataImporter.importData(
            rows: statsRows,
            fileName: 'Bound Browser Season Stats',
            entityType: 'PlayerStats',
          );
          importedSections++;
        }
      }

      if (importedSections == 0) {
        setState(() {
          _statusMessage =
              'No Roster, Schedule, or Stats tables were found on the current page.';
        });
      } else {
        setState(() {
          _statusMessage = 'Finished importing current page.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _statusMessage = 'Error: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isImporting = false);
      }
    }
  }

  /// Navigates the internal browser through Roster, Schedule, Season Stats, and
  /// Completed Game Box Scores, reading the rendered HTML of each page directly.
  Future<void> _startUniversalImport() async {
    if (_selectedSeasonId == -1) {
      setState(() => _statusMessage = 'Error: Please select a Target Season.');
      return;
    }

    setState(() {
      _isImporting = true;
      _statusMessage = 'Starting full import from browser...';
      _rosterResult = null;
      _scheduleResult = null;
      _seasonStatsResult = null;
      _importedBoxScoresCount = 0;
    });

    try {
      final liveUrl =
          await _webViewController?.currentUrl() ?? _urlController.text.trim();
      if (liveUrl.isEmpty) {
        throw Exception('Please navigate to a Bound team page first.');
      }

      // Check if the user is currently sitting on the login page
      final initialHtml = await _waitForDomAndReadHtml(expectTable: false);
      if (_isBoundSignInPage(initialHtml, liveUrl)) {
        setState(() {
          _statusMessage =
              'Bound requires sign-in for this season. Please sign in using the browser above, then click Import Everything again.';
        });
        return;
      }

      final cleanUrl = _deriveTeamBaseUrl(liveUrl);
      final rosterUrl = '$cleanUrl/roster';
      final scheduleUrl = '$cleanUrl/schedule';
      final statsUrl = '$cleanUrl/stats';

      // 1. Roster
      setState(() => _statusMessage = 'Navigating to Roster & reading page...');
      final rosterHtml = await _loadAndReadPageHtml(rosterUrl);

      if (_isBoundSignInPage(rosterHtml, _currentBrowserUrl)) {
        setState(() {
          _statusMessage =
              'Bound requires sign-in for this season. Please sign in using the browser above, then click Import Everything again.';
        });
        return;
      }

      _rosterRows = _rosterImporter.parseRosterHtml(
        html: rosterHtml,
        teamId: widget.teamId,
        seasonId: _selectedSeasonId,
      );

      setState(() =>
          _statusMessage = 'Importing ${_rosterRows!.length} Roster players...');
      _rosterResult = await _dataImporter.importData(
        rows: _rosterRows!,
        fileName: 'Bound Roster Auto',
        entityType: 'Player',
      );

      // 2. Schedule (Opponents + Games)
      setState(
          () => _statusMessage = 'Navigating to Schedule & reading page...');
      final scheduleHtml = await _loadAndReadPageHtml(scheduleUrl);

      if (_isBoundSignInPage(scheduleHtml, _currentBrowserUrl)) {
        setState(() {
          _statusMessage =
              'Bound requires sign-in for this season. Please sign in using the browser above, then click Import Everything again.';
        });
        return;
      }

      _scheduleRows = _scheduleImporter.parseScheduleHtml(
        html: scheduleHtml,
        seasonId: _selectedSeasonId,
        homeTeamId: widget.teamId,
        seasonYear: _seasonYear ?? widget.seasonYear,
      );

      final completedGameTargets =
          await _processAndImportScheduleRows(_scheduleRows!);

      // 3. Season Player Stats
      setState(
          () => _statusMessage = 'Navigating to Team Stats & reading page...');
      final statsHtml = await _loadAndReadPageHtml(statsUrl);
      if (!_isBoundSignInPage(statsHtml, _currentBrowserUrl)) {
        final statsRows = _statsImporter.parseStatsHtml(
          html: statsHtml,
          teamId: widget.teamId,
          seasonId: _selectedSeasonId,
        );
        if (statsRows.isNotEmpty) {
          setState(() => _statusMessage =
              'Importing ${statsRows.length} Season Player Stats...');
          _seasonStatsResult = await _dataImporter.importData(
            rows: statsRows,
            fileName: 'Bound Season Stats Auto',
            entityType: 'PlayerStats',
          );
        }
      }

      // 4. Completed Game Box Scores (/comps/.../stats)
      if (completedGameTargets.isNotEmpty) {
        int boxScoreSuccess = 0;
        for (int i = 0; i < completedGameTargets.length; i++) {
          final target = completedGameTargets[i];
          final gameId = target.gameId;
          final gameLink = target.gameLink;
          final label = target.label;

          // Skip if events already exist for this game
          final existingEvents = await DatabaseService.instance
              .query('Events', orderByChild: 'gameId', equalTo: gameId);
          if (existingEvents.isNotEmpty) {
            continue;
          }

          setState(() {
            _statusMessage =
                'Reading Box Score (${i + 1}/${completedGameTargets.length}): $label...';
          });

          final boxScoreUrl =
              gameLink.endsWith('/stats') ? gameLink : '$gameLink/stats';
          final boxScoreHtml = await _loadAndReadPageHtml(boxScoreUrl);

          if (_isBoundSignInPage(boxScoreHtml, _currentBrowserUrl)) {
            break;
          }

          final eventRows = _gameStatsImporter.parseGameStatsHtml(
            html: boxScoreHtml,
            gameId: gameId,
            teamId: widget.teamId,
            seasonId: _selectedSeasonId,
          );

          if (eventRows.isNotEmpty) {
            await _dataImporter.importData(
              rows: eventRows,
              fileName: 'Bound Game Box Score $gameId',
              entityType: 'GameEvent',
              config: const ImportConfig(batchSize: 50),
            );
            boxScoreSuccess++;
            if (mounted) {
              setState(() => _importedBoxScoresCount = boxScoreSuccess);
            }
          }
        }
      }

      // Navigate back to the team's schedule page when complete
      await _loadAndReadPageHtml(scheduleUrl, expectTable: false);

      if (mounted) {
        setState(() => _statusMessage = 'All Bound data imported successfully.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _statusMessage = 'Error: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isImporting = false);
      }
    }
  }

  /// Processes parsed schedule rows (Opponent Teams + Games), imports them,
  /// and returns a list of completed games with Bound `/comps/` links for box score import.
  Future<List<_CompletedGameTarget>> _processAndImportScheduleRows(
    List<ImportRow> scheduleRows,
  ) async {
    final teamRows =
        scheduleRows.where((r) => r.entityType == 'Team').toList();
    final gameRows =
        scheduleRows.where((r) => r.entityType == 'Game').toList();

    final opponentIdMap = <String, int>{};

    if (teamRows.isNotEmpty) {
      setState(() =>
          _statusMessage = 'Importing ${teamRows.length} Opponent Teams...');
      final teamResult = await _dataImporter.importData(
        rows: teamRows,
        fileName: 'Bound Schedule Opponents',
        entityType: 'Team',
      );

      for (final row in [
        ...teamResult.successRows,
        ...teamResult.skippedRows,
      ]) {
        final name = row.data['name'] as String?;
        final id = row.data['id'] as int?;
        if (name != null && id != null) {
          opponentIdMap[name] = id;
        }
      }
    }

    final existingGames = await Game.listFromSeasonId(_selectedSeasonId);
    final rowsToRemove = <ImportRow>[];
    final completedTargets = <_CompletedGameTarget>[];

    for (final gameRow in gameRows) {
      final opponentName = gameRow.data['opponentName']?.toString() ?? 'Game';
      if (opponentIdMap.containsKey(opponentName)) {
        final opponentId = opponentIdMap[opponentName];
        final isHome = gameRow.data['isHome'] == true;
        if (isHome) {
          gameRow.data['awayTeamId'] = opponentId;
        } else {
          gameRow.data['homeTeamId'] = opponentId;
        }
      }

      try {
        final newGameDate = DateTime.parse(gameRow.data['date'] as String);
        final newHomeId = gameRow.data['homeTeamId'];
        final newAwayId = gameRow.data['awayTeamId'];

        if (newHomeId != null && newAwayId != null) {
          Game? existingMatch;
          for (final g in existingGames) {
            if (g.date.year == newGameDate.year &&
                g.date.month == newGameDate.month &&
                g.date.day == newGameDate.day &&
                g.homeTeam.id == newHomeId &&
                g.awayTeam.id == newAwayId) {
              existingMatch = g;
              break;
            }
          }

          if (existingMatch != null) {
            rowsToRemove.add(gameRow);
            final link = gameRow.data['gameLinks']?.toString() ??
                existingMatch.gameLinks;

            // Update existing game if it was missing gameLinks or final score
            final isNowCompleted = gameRow.data['gameStatus'] == '9';
            if ((link != null &&
                    link.isNotEmpty &&
                    (existingMatch.gameLinks == null ||
                        existingMatch.gameLinks!.isEmpty)) ||
                (isNowCompleted && !existingMatch.isCompleted)) {
              await DatabaseService.instance.update(
                'Games',
                {
                  if (link != null && link.isNotEmpty) 'gameLinks': link,
                  if (isNowCompleted) ...{
                    'gameStatus': '9',
                    if (gameRow.data['homeTeamScore'] != null)
                      'homeTeamScore': gameRow.data['homeTeamScore'],
                    if (gameRow.data['awayTeamScore'] != null)
                      'awayTeamScore': gameRow.data['awayTeamScore'],
                  },
                },
                orderByChild: 'id',
                equalTo: existingMatch.id,
              );
            }

            if ((isNowCompleted || existingMatch.isCompleted) &&
                link != null &&
                link.contains('/comps/')) {
              completedTargets.add(_CompletedGameTarget(
                gameId: existingMatch.id,
                gameLink: link,
                label: opponentName,
              ));
            }
          }
        }
      } catch (e) {
        debugPrint('Error checking duplicate game: $e');
      }
    }

    for (final r in rowsToRemove) {
      gameRows.remove(r);
    }

    setState(
        () => _statusMessage = 'Importing ${gameRows.length} Schedule games...');
    _scheduleResult = await _dataImporter.importData(
      rows: gameRows,
      fileName: 'Bound Schedule Auto',
      entityType: 'Game',
    );

    for (final row in _scheduleResult!.successRows) {
      final gameId = row.data['id'] as int?;
      final link = row.data['gameLinks']?.toString();
      final isCompleted = row.data['gameStatus'] == '9';
      final opponentName = row.data['opponentName']?.toString() ?? 'Game';
      if (gameId != null &&
          isCompleted &&
          link != null &&
          link.contains('/comps/')) {
        completedTargets.add(_CompletedGameTarget(
          gameId: gameId,
          gameLink: link,
          label: opponentName,
        ));
      }
    }

    return completedTargets;
  }

  /// Imports a single game's box score when the user clicks "Import Current Page"
  /// while viewing a `/comps/...` page in the internal browser.
  Future<int> _importSingleGameBoxScoreFromHtml(
    String liveUrl,
    String html,
  ) async {
    final existingGames = await Game.listFromSeasonId(_selectedSeasonId);
    if (existingGames.isEmpty) {
      throw Exception(
        'No games found in the selected season yet. Please import the Schedule first.',
      );
    }

    // Match by comp ID in gameLinks if available
    final compMatch = RegExp(r'/comps/([a-zA-Z0-9]+)').firstMatch(liveUrl);
    final compId = compMatch?.group(1);

    Game? targetGame;
    if (compId != null) {
      for (final g in existingGames) {
        if (g.gameLinks != null && g.gameLinks!.contains(compId)) {
          targetGame = g;
          break;
        }
      }
    }

    // Fallback: match by opponent team name appearing in the page title/HTML
    if (targetGame == null) {
      final lowerHtml = html.toLowerCase();
      for (final g in existingGames) {
        final opponent = g.homeTeam.id == widget.teamId
            ? g.awayTeam.fullName
            : g.homeTeam.fullName;
        if (opponent.isNotEmpty &&
            lowerHtml.contains(opponent.toLowerCase())) {
          targetGame = g;
          break;
        }
      }
    }

    if (targetGame == null) {
      throw Exception(
        'Could not match this Bound game page to a game in the selected season. Try importing the Schedule first.',
      );
    }

    // Ensure we are on the /stats tab of the competition page
    String statsHtml = html;
    if (!liveUrl.toLowerCase().contains('/stats')) {
      final uri = Uri.parse(liveUrl);
      final statsUrl = '${uri.scheme}://${uri.host}${uri.path}/stats';
      statsHtml = await _loadAndReadPageHtml(statsUrl);
    }

    final eventRows = _gameStatsImporter.parseGameStatsHtml(
      html: statsHtml,
      gameId: targetGame.id,
      teamId: widget.teamId,
      seasonId: _selectedSeasonId,
    );

    if (eventRows.isEmpty) {
      return 0;
    }

    setState(() => _statusMessage =
        'Importing ${eventRows.length} box score events for ${targetGame!.displayName(widget.teamId)}...');

    await DatabaseService.instance
        .delete('Events', orderByChild: 'gameId', equalTo: targetGame.id);

    await _dataImporter.importData(
      rows: eventRows,
      fileName: 'Bound Browser Game Stats ${targetGame.id}',
      entityType: 'GameEvent',
      config: const ImportConfig(batchSize: 50),
    );

    setState(() => _importedBoxScoresCount += 1);
    return eventRows.length;
  }

  Future<void> _confirmDeleteSeasonData() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Season Data?'),
        content: const Text(
          'This will permanently delete ALL imported Players, Games, and Stats for the selected season. This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      setState(() {
        _isImporting = true;
        _statusMessage = 'Deleting season data...';
      });

      try {
        await _dataImporter.clearSeasonData(_selectedSeasonId);
        setState(() {
          _rosterResult = null;
          _scheduleResult = null;
          _seasonStatsResult = null;
          _importedBoxScoresCount = 0;
          _statusMessage = 'Season data deleted successfully.';
        });
      } catch (e) {
        setState(() => _statusMessage = 'Error deleting data: $e');
      } finally {
        setState(() => _isImporting = false);
      }
    }
  }
}

class _CompletedGameTarget {
  final int gameId;
  final String gameLink;
  final String label;

  const _CompletedGameTarget({
    required this.gameId,
    required this.gameLink,
    required this.label,
  });
}
