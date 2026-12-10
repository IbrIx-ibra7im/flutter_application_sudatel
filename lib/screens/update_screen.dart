import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../services/theme_service.dart';
import '../services/update_service.dart';
import '../widgets/update_dialog.dart';

class UpdateScreen extends StatefulWidget {
  const UpdateScreen({super.key});

  @override
  State<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends State<UpdateScreen> {
  String _currentVersion = '—';
  String _currentVersionCode = '—';
  List<String> _history = const [];
  bool _isChecking = false;
  bool? _englishOverride;
  String? _checkError;

  bool get _isEnglish =>
      _englishOverride ??
      (Localizations.localeOf(context).languageCode.toLowerCase() == 'en');

  String _text(String arabic, String english) =>
      _isEnglish ? english : arabic;

  @override
  void initState() {
    super.initState();
    _loadScreenData();
  }

  Future<void> _loadScreenData() async {
    final results = await Future.wait([
      PackageInfo.fromPlatform(),
      UpdateService.loadReleaseHistory(),
    ]);
    if (!mounted) return;
    setState(() {
      final packageInfo = results[0] as PackageInfo;
      _currentVersion = packageInfo.version;
      _currentVersionCode = packageInfo.buildNumber;
      _history = results[1] as List<String>;
    });
  }

  Future<void> _checkForUpdates() async {
    if (_isChecking) return;
    final previousCheck = UpdateService.lastCheckedAtNotifier.value;
    setState(() {
      _isChecking = true;
      _checkError = null;
    });
    await UpdateService.checkAndPromptUpdate(context, isManual: true);
    if (!mounted) return;
    setState(() {
      _isChecking = false;
      _checkError =
          UpdateService.lastCheckedAtNotifier.value == previousCheck
          ? _text(
              'تعذر الاتصال بـ GitHub. تحقق من الإنترنت وحاول مجدداً.',
              'Could not reach GitHub. Check your connection and try again.',
            )
          : null;
    });
    await _loadScreenData();
  }

  Future<void> _showUpdateDialog(AppUpdateInfo info) async {
    if (!info.hasUpdate) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => UpdateDialog(updateInfo: info),
    );
    if (mounted) {
      final history = await UpdateService.loadReleaseHistory();
      if (!mounted) return;
      setState(() {
        _history = history;
      });
    }
  }

  String _lastCheckedLabel(DateTime? date) {
    if (date == null) return _text('لم يتم الفحص بعد', 'Not checked yet');
    final local = date.toLocal();
    return '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')} '
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final update = UpdateService.lastUpdateInfo;
    final primary = Theme.of(context).colorScheme.primary;
    final textDirection = _isEnglish ? TextDirection.ltr : TextDirection.rtl;
    final updateLabel = update?.hasUpdate == true
        ? _text('يوجد إصدار جديد', 'Update available')
        : _text('محدث', 'Up to date');

    return Directionality(
      textDirection: textDirection,
      child: Scaffold(
        backgroundColor: context.scaffoldBgColor,
        appBar: AppBar(
          title: Text(_text('تحديث التطبيق', 'App updates')),
          backgroundColor: primary,
          foregroundColor: Theme.of(context).colorScheme.onPrimary,
          actions: [
            TextButton(
              onPressed: () => setState(() {
                _englishOverride = !_isEnglish;
              }),
              child: Text(
                _isEnglish ? 'عربي' : 'EN',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onPrimary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Card(
                  color: context.cardBgColor,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(22),
                    side: BorderSide(color: context.borderColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: Image.asset(
                            'lib/assets/images/app_icon.png',
                            width: 76,
                            height: 76,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) => Icon(
                              Icons.location_on_rounded,
                              size: 68,
                              color: primary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _text('دليل المواقع', 'Site Guide'),
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 18),
                        _infoRow(
                          _text('الإصدار الحالي', 'Current version'),
                          'v$_currentVersion ($_currentVersionCode)',
                          primary,
                        ),
                        const SizedBox(height: 10),
                        _infoRow(
                          _text('آخر إصدار', 'Latest version'),
                          update == null
                              ? '—'
                              : 'v${update.version}'
                                  '${update.versionCode == null ? '' : ' (${update.versionCode})'}',
                          primary,
                        ),
                        const SizedBox(height: 10),
                        ValueListenableBuilder<DateTime?>(
                          valueListenable: UpdateService.lastCheckedAtNotifier,
                          builder: (context, checkedAt, _) => _infoRow(
                            _text('آخر فحص', 'Last checked'),
                            _lastCheckedLabel(checkedAt),
                            primary,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _infoRow(
                          _text('الحالة', 'Status'),
                          updateLabel,
                          update?.hasUpdate == true
                              ? Colors.green
                              : primary,
                        ),
                        if (update != null) ...[
                          const Divider(height: 28),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              update.title,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                          ),
                          if (update.publishedAt != null) ...[
                            const SizedBox(height: 6),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                _text('تاريخ الإصدار: ', 'Released: ') +
                                    _lastCheckedLabel(update.publishedAt),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          ],
                          if (update.fileSizeBytes != null) ...[
                            const SizedBox(height: 6),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                '${_text('حجم التحديث: ', 'Download size: ')}'
                                '${update.formattedFileSize}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          ],
                          if (update.description.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(update.description),
                            ),
                          ],
                          if (update.releaseNotesList.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Text(
                              _text(
                                'المميزات والإصلاحات (${update.releaseNotesList.length})',
                                'Changes (${update.releaseNotesList.length})',
                              ),
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 8),
                            for (final note in update.releaseNotesList)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      Icons.check_circle_outline_rounded,
                                      size: 18,
                                      color: primary,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(child: Text(note)),
                                  ],
                                ),
                              ),
                          ],
                          if (update.isMandatory)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Text(
                                _text(
                                  'هذا التحديث مطلوب للاستمرار.',
                                  'This update is required to continue.',
                                ),
                                style: const TextStyle(
                                  color: Colors.red,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                        ],
                        if (_checkError != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _checkError!,
                            style: const TextStyle(color: Colors.red),
                          ),
                        ],
                        const SizedBox(height: 18),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _isChecking ? null : _checkForUpdates,
                            icon: _isChecking
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.refresh_rounded),
                            label: Text(
                              _isChecking
                                  ? _text('جارٍ الفحص...', 'Checking...')
                                  : _text('فحص التحديثات', 'Check for updates'),
                            ),
                          ),
                        ),
                        if (update != null && update.hasUpdate) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: () => _showUpdateDialog(update),
                              icon: const Icon(Icons.download_rounded),
                              label: Text(
                                _text('تحميل التحديث', 'Download update'),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        TextButton.icon(
                          onPressed: () => UpdateService.openReleasesPage(
                            context,
                            url: update?.releaseTagUrl,
                          ),
                          icon: const Icon(Icons.open_in_new_rounded),
                          label: Text(
                            _text('فتح GitHub Releases', 'Open GitHub Releases'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  color: context.cardBgColor,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: BorderSide(color: context.borderColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _text('سجل الإصدارات', 'Release history'),
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 10),
                        if (_history.isEmpty)
                          Text(
                            _text(
                              'ستظهر الإصدارات التي تم تنزيلها هنا.',
                              'Downloaded releases will appear here.',
                            ),
                          )
                        else
                          for (final version in _history)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              leading: Icon(
                                Icons.verified_rounded,
                                color: primary,
                              ),
                              title: Text('v$version'),
                            ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _infoRow(String label, String value, Color accent) {
    return Row(
      children: [
        Expanded(child: Text(label)),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(color: accent, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}
