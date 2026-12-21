import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:provider/provider.dart';
import 'package:team_sync/l10n/app_localizations.dart';
import 'package:team_sync/main_common.dart';
import 'package:team_sync/features/teams/models/team.dart';
import 'package:team_sync/core/services/app_update_service.dart';
import 'package:team_sync/core/services/auth_service.dart';
import 'package:team_sync/core/services/database_service.dart';
import 'package:team_sync/core/services/locale_notifier.dart';
import 'package:team_sync/core/utils/navigation_helper.dart';
import 'package:team_sync/core/widgets/breadcrumbs.dart';
import 'package:team_sync/core/widgets/standard_appbar.dart';
import 'package:go_router/go_router.dart';
import 'package:team_sync/features/admin/services/admin_service.dart';
import 'package:team_sync/features/admin/services/demo_data_seeder_service.dart';
import 'package:team_sync/features/data_import/widgets/data_import_page.dart';
import 'package:team_sync/features/sports/services/sport_strategy.dart';
import 'package:team_sync/features/social_media/widgets/twitter_settings_page.dart';
import 'package:team_sync/features/teams/widgets/team_management_page.dart';

import 'package:team_sync/core/widgets/markdown_viewer.dart';
import 'package:team_sync/features/admin/widgets/migration_tool.dart';

class SettingsPage extends StatefulWidget {
  final Team? team;

  const SettingsPage({required this.team, super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  @override
  void initState() {
    super.initState();
    unawaited(AppUpdateService.instance.initialize());
  }

  IconData _getAuthProviderIcon(String authProvider) {
    switch (authProvider) {
      case 'Google':
        return Icons.g_mobiledata;
      case 'Apple':
        return Icons.apple;
      case 'Email':
        return Icons.email_outlined;
      default:
        return Icons.account_circle;
    }
  }

  /// Get the name of the authentication provider (Google, Apple, or Email)
  String _getAuthProviderName() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return 'Unknown';

    // Check provider data to determine which provider was used
    for (var provider in user.providerData) {
      if (provider.providerId == 'google.com') {
        return 'Google';
      } else if (provider.providerId == 'apple.com') {
        return 'Apple';
      } else if (provider.providerId == 'password') {
        return 'Email';
      }
    }

    // Fallback - check email domain
    if (user.email?.contains('@privaterelay.appleid.com') == true) {
      return 'Apple';
    }

    return 'Email';
  }

  /// Get the display name for a locale code
  String _getLocaleName(String languageCode) {
    switch (languageCode) {
      case 'en':
        return 'English';
      case 'es':
        return 'Español';
      case 'fr':
        return 'Français';
      case 'de':
        return 'Deutsch';
      case 'it':
        return 'Italiano';
      case 'pt':
        return 'Português';
      default:
        return languageCode.toUpperCase();
    }
  }

  /// Handle user logout
  Future<void> _handleLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        final loc = AppLocalizations.of(context)!;
        return AlertDialog(
          title: Text(loc.logOut),
          content: Text(loc.logOutConfirmation),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(loc.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: TextButton.styleFrom(
                foregroundColor: Colors.red,
              ),
              child: Text(loc.logOut),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      try {
        // Close any open database
        await DatabaseService.instance.close();

        // Clear last used database from secure storage
        const storage = FlutterSecureStorage();
        await storage.delete(key: 'last_db_used');

        // Sign out from Firebase
        await AuthService.instance.signOut();

        if (mounted) {
          // Show confirmation
          final loc = AppLocalizations.of(context)!;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(loc.loggedOutSuccessfully),
              backgroundColor: Colors.green,
            ),
          );

          // Navigate to home to trigger fresh state
          // Using replaceRoute to ensure TeamHomePage rebuilds with clean state
          NavigationHelper.replaceRoute(context, '/');
        }
      } catch (e) {
        debugPrint('Error during logout: $e');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Error logging out: $e'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final user = FirebaseAuth.instance.currentUser;
    final authProvider = _getAuthProviderName();

    return Scaffold(
      appBar: buildStandardAppBar(
        context: context,
        team: widget.team,
        title: Text(loc.settings),
      ),
      body: Consumer2<ThemeNotifier, LocaleNotifier>(
        builder: (context, themeNotifier, localeNotifier, child) {
          return ListView(
            children: [
              if (widget.team != null) ...[
                Breadcrumbs(
                  items: buildTeamBreadcrumbs(
                    databaseId: DatabaseService.instance.publicShareId ?? '',
                    teamName: widget.team!.fullName,
                    additionalLabel: 'Settings',
                  ),
                ),
              ],
              // Team Section
              if (widget.team != null &&
                  widget.team!
                      .isTeamAdmin(FirebaseAuth.instance.currentUser?.uid)) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 8.0),
                  child: Text(
                    'TEAM INFORMATION',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Colors.grey,
                    ),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.edit),
                  title: Text(loc.renameTeam),
                  trailing: const Icon(Icons.arrow_forward_ios),
                  onTap: () => _showEditNameDialog(context),
                ),
                const Divider(),
              ],
              // Account Section (hidden on web)
              Visibility(
                visible: !kIsWeb,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 8.0),
                      child: Text(
                        loc.account,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Colors.grey,
                        ),
                      ),
                    ),
                    if (user != null) ...[
                      ListTile(
                        leading: const Icon(Icons.account_circle),
                        title: Text(user.email ?? loc.noEmail),
                        subtitle: Row(
                          children: [
                            Icon(
                              _getAuthProviderIcon(authProvider),
                              size: 16,
                            ),
                            const SizedBox(width: 4),
                            Text(loc.signedInWith(authProvider)),
                          ],
                        ),
                      ),
                      ListTile(
                        leading: const Icon(Icons.logout, color: Colors.red),
                        title: Text(
                          loc.logOut,
                          style: const TextStyle(color: Colors.red),
                        ),
                        onTap: _handleLogout,
                      ),
                    ] else ...[
                      ListTile(
                        leading: const Icon(Icons.account_circle),
                        title: Text(loc.notSignedIn),
                        subtitle: Text(loc.signInToAccessCloudDatabases),
                      ),
                    ],
                    const Divider(),
                  ],
                ),
              ),
              // Appearance Section
              Padding(
                padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 8.0),
                child: Text(
                  loc.appearance,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey,
                  ),
                ),
              ),
              SwitchListTile(
                title: Text(loc.automaticTheme),
                subtitle: Text(loc.automaticThemeSwitchDescription),
                value: themeNotifier.isAutoMode,
                onChanged: (bool value) {
                  themeNotifier.setAutoMode(value);
                },
              ),
              const Divider(),
              RadioListTile<ThemeMode>(
                title: Text(loc.lightMode),
                value: ThemeMode.light,
                groupValue: themeNotifier.themeMode,
                onChanged: themeNotifier.isAutoMode
                    ? null
                    : (ThemeMode? value) {
                        if (value != null) {
                          themeNotifier.setThemeMode(value);
                        }
                      },
              ),
              RadioListTile<ThemeMode>(
                title: Text(loc.themeDarkMode),
                value: ThemeMode.dark,
                groupValue: themeNotifier.themeMode,
                onChanged: themeNotifier.isAutoMode
                    ? null
                    : (ThemeMode? value) {
                        if (value != null) {
                          themeNotifier.setThemeMode(value);
                        }
                      },
              ),
              RadioListTile<ThemeMode>(
                title: Text(loc.systemDefaultTheme),
                value: ThemeMode.system,
                groupValue: themeNotifier.themeMode,
                onChanged: themeNotifier.isAutoMode
                    ? null
                    : (ThemeMode? value) {
                        if (value != null) {
                          themeNotifier.setThemeMode(value);
                        }
                      },
              ),
              const Divider(),
              // Language Section
              Padding(
                padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 8.0),
                child: Text(
                  loc.language,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey,
                  ),
                ),
              ),
              RadioListTile<String?>(
                title: Text(loc.systemDefaultLanguage),
                subtitle: Text(
                  localeNotifier.locale == null
                      ? '${loc.currently}: ${_getLocaleName(Localizations.localeOf(context).languageCode)}'
                      : loc.useDeviceLanguage,
                  style: const TextStyle(fontSize: 12),
                ),
                value: null,
                groupValue: localeNotifier.locale?.languageCode,
                onChanged: (String? value) {
                  localeNotifier.resetToSystemDefault();
                },
              ),
              RadioListTile<String>(
                title: const Text('🇺🇸 English'),
                value: 'en',
                groupValue: localeNotifier.locale?.languageCode,
                onChanged: (String? value) {
                  if (value != null) {
                    localeNotifier.setLocale(Locale(value));
                  }
                },
              ),
              RadioListTile<String>(
                title: const Text('🇪🇸 Español'),
                value: 'es',
                groupValue: localeNotifier.locale?.languageCode,
                onChanged: (String? value) {
                  if (value != null) {
                    localeNotifier.setLocale(Locale(value));
                  }
                },
              ),
              RadioListTile<String>(
                title: const Text('🇫🇷 Français'),
                value: 'fr',
                groupValue: localeNotifier.locale?.languageCode,
                onChanged: (String? value) {
                  if (value != null) {
                    localeNotifier.setLocale(Locale(value));
                  }
                },
              ),
              RadioListTile<String>(
                title: const Text('🇩🇪 Deutsch'),
                value: 'de',
                groupValue: localeNotifier.locale?.languageCode,
                onChanged: (String? value) {
                  if (value != null) {
                    localeNotifier.setLocale(Locale(value));
                  }
                },
              ),
              RadioListTile<String>(
                title: const Text('🇮🇹 Italiano'),
                value: 'it',
                groupValue: localeNotifier.locale?.languageCode,
                onChanged: (String? value) {
                  if (value != null) {
                    localeNotifier.setLocale(Locale(value));
                  }
                },
              ),
              RadioListTile<String>(
                title: const Text('🇧🇷 Português'),
                value: 'pt',
                groupValue: localeNotifier.locale?.languageCode,
                onChanged: (String? value) {
                  if (value != null) {
                    localeNotifier.setLocale(Locale(value));
                  }
                },
              ),
              const Divider(),
              // Other Settings Section
              Padding(
                padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 8.0),
                child: Text(
                  loc.other,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey,
                  ),
                ),
              ),
              Visibility(
                visible: !kIsWeb,
                child: ListTile(
                  leading: const Icon(Icons.share),
                  title: Text(loc.twitterSettings),
                  trailing: const Icon(Icons.arrow_forward_ios),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (context) =>
                            TwitterSettingsPage(team: widget.team),
                      ),
                    );
                  },
                ),
              ),
              ListTile(
                leading: const Icon(Icons.privacy_tip),
                title: Text(loc.privacyPolicy),
                trailing: const Icon(Icons.arrow_forward_ios),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (context) => const MarkdownViewer(
                        file: 'PRIVACY_POLICY.md',
                      ),
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.description),
                title: Text(loc.termsOfUse),
                trailing: const Icon(Icons.arrow_forward_ios),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (context) => const MarkdownViewer(
                        file: 'TERMS_OF_USE.md',
                      ),
                    ),
                  );
                },
              ),
              ListenableBuilder(
                listenable: AppUpdateService.instance,
                builder: (context, _) {
                  final updateService = AppUpdateService.instance;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!kIsWeb)
                        ListTile(
                          key: const ValueKey('settings_check_for_updates'),
                          leading: const Icon(Icons.system_update),
                          title: Text(loc.checkForUpdates),
                          subtitle: Text(
                            _getUpdateSubtitle(loc, updateService),
                          ),
                          trailing: updateService.isBusy
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.refresh),
                          enabled: !updateService.isBusy,
                          onTap: () => _handleCheckForUpdates(context),
                        ),
                      ListTile(
                        key: const ValueKey('settings_about'),
                        leading: const Icon(Icons.info_outline),
                        title: Text(loc.about),
                        subtitle: Text(
                          _formatVersionLabel(loc, updateService),
                        ),
                        trailing: const Icon(Icons.arrow_forward_ios),
                        onTap: () => _showAboutDialog(context),
                      ),
                    ],
                  );
                },
              ),
              const Divider(),
              Visibility(
                visible: !kIsWeb,
                child: ListTile(
                  leading: const Icon(Icons.build, color: Colors.orange),
                  title: const Text('Run Data Migration (Admin)'),
                  subtitle: const Text('Fix missing compound keys'),
                  trailing: const Icon(Icons.arrow_forward_ios),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (context) => const MigrationTool(),
                      ),
                    );
                  },
                ),
              ),
              if ((AdminService.instance.isAdmin ||
                      DemoDataSeederService.instance.isDemoAccount) &&
                  !kIsWeb)
                ListTile(
                  key: const ValueKey('settings_seed_demo_data'),
                  leading:
                      const Icon(Icons.auto_awesome, color: Colors.teal),
                  title: const Text('Seed / Reset App Store Demo Data'),
                  subtitle: const Text(
                      'Populate Soccer & Basketball review demo databases'),
                  trailing: const Icon(Icons.arrow_forward_ios),
                  onTap: () => _showSeedDemoDataDialog(context),
                ),
              if (AdminService.instance.isAdmin && !kIsWeb)
                ListTile(
                  leading:
                      const Icon(Icons.manage_accounts, color: Colors.purple),
                  title: const Text('Manage Teams (Admin)'),
                  subtitle: const Text('Edit, Merge, or Delete Teams'),
                  trailing: const Icon(Icons.arrow_forward_ios),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (context) => const TeamManagementPage(),
                      ),
                    );
                  },
                ),
              if (AdminService.instance.isAdmin)
                ListTile(
                  leading: const Icon(Icons.cloud_upload, color: Colors.blue),
                  title: Text(loc.importSeason),
                  subtitle: Text(loc.importTeamsPlayersGamesStats),
                  trailing: const Icon(Icons.arrow_forward_ios),
                  onTap: () {
                    if (widget.team != null) {
                      Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (context) =>
                              DataImportPage(team: widget.team),
                        ),
                      );
                    } else {
                      context.go('/import');
                    }
                  },
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showEditNameDialog(BuildContext context) async {
    if (widget.team == null) return;

    final loc = AppLocalizations.of(context)!;
    final nameController = TextEditingController(text: widget.team!.fullName);
    final shortNameController =
        TextEditingController(text: widget.team!.shortName);

    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(loc.renameTeam),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: InputDecoration(
                labelText: loc.teamName,
                hintText: loc.teamName,
              ),
              autofocus: true,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: shortNameController,
              decoration: InputDecoration(
                labelText: loc.teamShortName,
                hintText: loc.teamShortName,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(loc.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(loc.save),
          ),
        ],
      ),
    );

    if (result == true && context.mounted) {
      if (nameController.text.isEmpty || shortNameController.text.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please enter both names')),
        );
        return;
      }

      try {
        await DatabaseService.instance.update(
          'Teams',
          {
            'fullName': nameController.text,
            'shortName': shortNameController.text,
          },
          key: widget.team!.id.toString(),
        );
        Team.clearCache();

        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(loc.teamNameUpdated)),
          );
          // Note: Since widget.team is final, it won't reflect the change immediately in this page's breadcrumbs
          // but the change is saved in the database.
          setState(() {});
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(loc.errorSaving(e.toString())),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
        }
      }
    }
  }

  Future<void> _showSeedDemoDataDialog(BuildContext context) async {
    final currentSport = SportStrategy.current.sportId;
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('App Store Review Demo Data'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Seed or reset realistic demo data (teams, 2 seasons, full roster, awards, completed games with box scores, and a live in-progress game).',
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(dialogContext)
                    .colorScheme
                    .surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const SelectableText(
                'App Store Review Login:\n'
                'Email: ${DemoDataSeederService.defaultReviewEmail}\n'
                'Password: ${DemoDataSeederService.defaultReviewPassword}',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(dialogContext, 'current'),
            child: Text(
                'Seed ${currentSport == 'basketball' ? 'Basketball' : 'Soccer'} Only'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, 'both'),
            child: const Text('Seed Both Sports'),
          ),
        ],
      ),
    );

    if (action == null || !context.mounted) return;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    try {
      final dbName = action == 'both'
          ? await DemoDataSeederService.instance.seedBothSportsDemoDatabases()
          : await DemoDataSeederService.instance
              .seedDemoDatabaseForSport(currentSport);
      if (context.mounted) {
        Navigator.pop(context); // Dismiss loading spinner
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Demo database "$dbName" seeded and opened!'),
            backgroundColor: Colors.green,
          ),
        );
        NavigationHelper.replaceRoute(context, '/');
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error seeding demo data: $e'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  String _formatVersionLabel(
    AppLocalizations loc,
    AppUpdateService updateService,
  ) {
    final base =
        '${loc.version} ${updateService.installedVersion} (${loc.buildNumber} ${updateService.installedBuildNumber})';
    final patchNumber = updateService.currentPatchNumber;
    if (patchNumber != null) {
      return '$base • ${loc.patchNumber(patchNumber)}';
    }
    return base;
  }

  String _getUpdateSubtitle(
    AppLocalizations loc,
    AppUpdateService updateService,
  ) {
    if (updateService.isDownloadingUpdate) {
      return loc.downloadingUpdate;
    }
    if (updateService.isCheckingForUpdates) {
      return loc.checkingForUpdates;
    }
    if (updateService.isUpdateReady) {
      return loc.updateReadyRestartShort;
    }
    return loc.checkForUpdatesSubtitle;
  }

  Future<void> _handleCheckForUpdates(BuildContext context) async {
    final loc = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final result = await AppUpdateService.instance.checkForUpdateAndDownload(
      isManual: true,
    );

    if (!context.mounted) return;

    final String message;
    Color? backgroundColor;
    switch (result) {
      case AppUpdateCheckResult.updateDownloaded:
      case AppUpdateCheckResult.restartRequired:
        message = loc.updateReadyBannerMessage;
        backgroundColor = Theme.of(context).colorScheme.primary;
      case AppUpdateCheckResult.upToDate:
        message = loc.appIsUpToDate;
      case AppUpdateCheckResult.unavailable:
        message = loc.updateCheckUnavailable;
      case AppUpdateCheckResult.failed:
        message = loc.updateCheckFailed;
        backgroundColor = Theme.of(context).colorScheme.error;
    }

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: backgroundColor,
        ),
      );
  }

  void _showAboutDialog(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    String appName = 'TeamSync';
    Widget? appIcon;
    try {
      final strategy = SportStrategy.current;
      appName = strategy.appTitle;
      appIcon = Image.asset(
        strategy.appIconAsset,
        width: 48,
        height: 48,
        errorBuilder: (_, __, ___) => const Icon(Icons.sports, size: 48),
      );
    } catch (_) {
      // Fallback when SportStrategy is not initialized (e.g. isolated tests).
    }

    showAboutDialog(
      context: context,
      applicationName: appName,
      applicationVersion: _formatVersionLabel(loc, AppUpdateService.instance),
      applicationIcon: appIcon,
    );
  }
}
