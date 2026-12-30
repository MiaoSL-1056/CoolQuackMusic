const bool kTvBuild = bool.fromEnvironment('MD3_TV');

const bool kFullBuild = bool.fromEnvironment('MD3_FULL');

const bool kStemSeparationAvailable = kFullBuild;

const double kTvOverscanInset = 48;

const double kTvMinTextScale = 1.15;

const double kTvMaxBlurSigma = 12.0;

double tvBlurSigma(double sigma) {
  if (!kTvBuild) return sigma;
  return sigma > kTvMaxBlurSigma ? kTvMaxBlurSigma : sigma;
}
