# Security

Report issues with the latest release [privately on GitHub](https://github.com/lenni991/LynxDisplay/security/advisories/new). Include your macOS version and steps to reproduce. Remove personal information and display serial numbers.

## Trust and permissions

- The [tap](https://github.com/lenni991/homebrew-tap) builds Swift source locally and checks its SHA-256 before building. A checksum verifies the downloaded file against the formula. Review both before installing.
- The build enables the hardened runtime and uses a local ad hoc signature. Apple has not notarized this release. Keep macOS protections enabled.
- Brightness keys are off on a fresh installation. Enabling them requires broad macOS control permission. You can use the sliders and layout switcher without it. Rebuilds may require renewed approval.
- Some display controls use private system functions and may stop working after a macOS update.

CI builds the app, verifies its signature and bundle, checks for unexpected entitlements and library dependencies, and runs the [test suite](docs/development.md). These checks have limited scope. No independent security audit has been performed.
