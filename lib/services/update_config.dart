class UpdateConfig {
  const UpdateConfig._();

  static const String githubOwner = 'IbrIx-ibra7im';
  static const String repository = 'flutter_application_sudatel';
  static const String userAgent = 'DaleelAlMawaqi-Updater';
  static const String manifestAssetName = 'update.json';
  static const Duration requestTimeout = Duration(seconds: 15);

  static String get releasesUrl =>
      'https://github.com/$githubOwner/$repository/releases';

  static String get announcementsUrl =>
      'https://raw.githubusercontent.com/$githubOwner/$repository/main/message.json';

  static Uri get latestReleaseApiUrl => Uri.https(
    'api.github.com',
    '/repos/$githubOwner/$repository/releases/latest',
  );
}
