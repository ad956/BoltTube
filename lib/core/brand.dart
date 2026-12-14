/// The app's display name. Change it here and in android/app/src/main/res/values/strings.xml.
/// The save folders under Movies and Music use APP_FOLDER in MediaStoreSaver.kt; moving it
/// changes where new files land, so change it together with the name.
const appName = 'BoltTube';

const appVersion = '1.0.0';

/// The CI run that built this copy; 0 for a build made by hand.
const appBuild = int.fromEnvironment('BUILD_NUMBER');

const sourceUrl = 'https://github.com/ad956/BoltTube';

/// The newest published release, read to tell people a new version is out.
const releasesApi = 'https://api.github.com/repos/ad956/BoltTube/releases/latest';
