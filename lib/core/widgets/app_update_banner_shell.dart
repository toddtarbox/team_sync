import 'dart:async';

import 'package:flutter/material.dart';
import 'package:team_sync/core/services/app_update_service.dart';
import 'package:team_sync/l10n/app_localizations.dart';

/// Wraps the app root to initialize [AppUpdateService], check for Shorebird
/// updates on app resume, and render a dismissible top banner when:
/// 1. An OTA update has been downloaded and requires an app restart, or
/// 2. The app has just launched into a newer store version or Shorebird patch.
class AppUpdateBannerShell extends StatefulWidget {
  final Widget child;
  final AppUpdateService? updateService;
  final bool autoInitialize;

  const AppUpdateBannerShell({
    super.key,
    required this.child,
    this.updateService,
    this.autoInitialize = true,
  });

  @override
  State<AppUpdateBannerShell> createState() => _AppUpdateBannerShellState();
}

class _AppUpdateBannerShellState extends State<AppUpdateBannerShell>
    with WidgetsBindingObserver {
  AppUpdateService get _service =>
      widget.updateService ?? AppUpdateService.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.autoInitialize) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_service.initialize());
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_service.checkForUpdateAndDownload(isManual: false));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _service,
      builder: (context, _) {
        final banner = _buildActiveBanner(context);
        final hasBanner = banner != null;

        return Column(
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: banner ?? const SizedBox.shrink(),
            ),
            Expanded(
              child: hasBanner
                  ? MediaQuery.removePadding(
                      context: context,
                      removeTop: true,
                      child: widget.child,
                    )
                  : widget.child,
            ),
          ],
        );
      },
    );
  }

  Widget? _buildActiveBanner(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    if (_service.showRestartBanner) {
      return _TopUpdateBanner(
        key: const ValueKey('app_update_restart_banner'),
        dismissButtonKey: const ValueKey('app_update_restart_banner_dismiss'),
        backgroundColor: colorScheme.primaryContainer,
        foregroundColor: colorScheme.onPrimaryContainer,
        borderColor: colorScheme.primary.withValues(alpha: 0.25),
        icon: Icons.system_update,
        message: loc?.updateReadyBannerMessage ??
            'An update is ready! Close and reopen the app to apply it.',
        dismissTooltip: loc?.dismiss ?? 'Dismiss',
        onDismiss: _service.dismissRestartBanner,
      );
    }

    if (_service.showUpdateSuccessBanner) {
      final baseMessage = loc?.appUpdatedToVersion(_service.appVersion) ??
          'App updated to v${_service.appVersion}!';
      final patchNumber = _service.currentPatchNumber;
      final message = patchNumber != null
          ? '$baseMessage (${loc?.patchNumber(patchNumber) ?? 'Patch $patchNumber'})'
          : baseMessage;

      return _TopUpdateBanner(
        key: const ValueKey('app_update_success_banner'),
        dismissButtonKey: const ValueKey('app_update_success_banner_dismiss'),
        backgroundColor:
            isDark ? Colors.green.shade900 : Colors.green.shade50,
        foregroundColor:
            isDark ? Colors.green.shade100 : Colors.green.shade900,
        borderColor:
            isDark ? Colors.green.shade700 : Colors.green.shade200,
        icon: Icons.check_circle_outline,
        message: message,
        dismissTooltip: loc?.dismiss ?? 'Dismiss',
        onDismiss: _service.dismissUpdateSuccessBanner,
      );
    }

    return null;
  }
}

class _TopUpdateBanner extends StatelessWidget {
  final Key dismissButtonKey;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color borderColor;
  final IconData icon;
  final String message;
  final String dismissTooltip;
  final VoidCallback onDismiss;

  const _TopUpdateBanner({
    super.key,
    required this.dismissButtonKey,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.borderColor,
    required this.icon,
    required this.message,
    required this.dismissTooltip,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: backgroundColor,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: borderColor, width: 1),
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Icon(icon, color: foregroundColor, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    message,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: foregroundColor,
                          fontWeight: FontWeight.w500,
                        ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  key: dismissButtonKey,
                  icon: Icon(Icons.close, color: foregroundColor, size: 20),
                  tooltip: dismissTooltip,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  onPressed: onDismiss,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
