// The download page's links. Each stays empty until the thing it points at exists, and the
// page shows "Not yet" for an empty one, so the live site never links to a missing file.

/** The notarized Mac app: a GitHub release asset of the public source repository, for example
 *  https://github.com/<owner>/<repo>/releases/latest/download/Semperine.zip */
export const macDownload = 'https://github.com/Semperine/semperine/releases/latest/download/Semperine.zip';

/** The public TestFlight link from App Store Connect: https://testflight.apple.com/join/<code> */
export const iPhoneTestFlight = 'https://testflight.apple.com/join/7qMSfzvF';

/** The public source repository made with scripts/make-public-snapshot.sh. */
export const sourceRepository = 'https://github.com/Semperine/semperine';

/** Where questions and problems go: the public repository's issues. */
export const supportIssues = 'https://github.com/Semperine/semperine/issues';
