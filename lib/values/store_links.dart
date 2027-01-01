import 'package:vernet/values/build_flavor.dart';

/// Every external listing the app points at, in one place.
///
/// Keep the upstream project and store links for attribution and support.
/// The fork's Android GitHub releases have their own update channel.
const String githubRepositoryUrl = 'https://github.com/osociety/vernet';
const String githubIssuesUrl = '$githubRepositoryUrl/issues';
const String githubReleasesUrl = '$githubRepositoryUrl/releases';
const String githubLatestReleaseUrl = '$githubReleasesUrl/latest';

/// Newest stable release, as GitHub has already filtered out drafts and
/// pre-releases.
const String githubLatestReleaseApiUrl =
    'https://api.github.com/repos/osociety/vernet/releases/latest';

/// Newest release of any kind, which is what a beta tester is offered.
const String githubReleasesApiUrl =
    'https://api.github.com/repos/osociety/vernet/releases';

const String githubDevReleasesUrl = 'https://github.com/elt7/vernet/releases';
const String githubDevReleasesApiUrl =
    'https://api.github.com/repos/elt7/vernet/releases';

/// Only the Android GitHub (dev) build follows the fork's releases. Store,
/// F-Droid and unflavored builds retain the original links.
String githubUpdateReleasesUrlFor({String flavor = appFlavor}) =>
    flavor == 'dev' ? githubDevReleasesUrl : githubReleasesUrl;

const String playStoreListingUrl =
    'https://play.google.com/store/apps/details?id=org.fsociety.vernet.store';

/// The page that moves a Play install onto the beta track.
const String playBetaOptInUrl =
    'https://play.google.com/apps/testing/org.fsociety.vernet.store';

const String microsoftStoreListingUrl =
    'https://apps.microsoft.com/detail/9N1170N3PHMM';
const String snapStoreListingUrl = 'https://snapcraft.io/vernet';

const String youtubeChannelUrl = 'https://www.youtube.com/@vernet-app';

/// The channel's community tab, where release posts and polls land.
const String youtubeCommunityUrl = '$youtubeChannelUrl/community';
