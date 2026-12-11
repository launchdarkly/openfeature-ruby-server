# Changelog

## [0.5.0](https://github.com/launchdarkly/openfeature-ruby-server/compare/0.4.0...0.5.0) (2026-12-11)


### ⚠ BREAKING CHANGES

* Support waiting indefinitely for initialization ([#36](https://github.com/launchdarkly/openfeature-ruby-server/issues/36))

### Features

* Support waiting indefinitely for initialization ([#36](https://github.com/launchdarkly/openfeature-ruby-server/issues/36)) ([51fa9a9](https://github.com/launchdarkly/openfeature-ruby-server/commit/51fa9a997a5971e49256693e7d093d964eb23ddd))


### Bug Fixes

* Convert OpenFeature context values to LaunchDarkly values ([#47](https://github.com/launchdarkly/openfeature-ruby-server/issues/47)) ([1f5f8e8](https://github.com/launchdarkly/openfeature-ruby-server/commit/1f5f8e802853e138f97516e95691969cec4d4e5a))
* Log invalid context kinds at error level ([#49](https://github.com/launchdarkly/openfeature-ruby-server/issues/49)) ([9564ecf](https://github.com/launchdarkly/openfeature-ruby-server/commit/9564ecfb5306bea2b2f625954436b8f6d9f8cdd7))
* Normalize nested multi-context attribute keys ([#46](https://github.com/launchdarkly/openfeature-ruby-server/issues/46)) ([2e97390](https://github.com/launchdarkly/openfeature-ruby-server/commit/2e9739021339011979eba963b0264fe108b27611))
* Reject mixed-type private attribute lists ([#48](https://github.com/launchdarkly/openfeature-ruby-server/issues/48)) ([9337e38](https://github.com/launchdarkly/openfeature-ruby-server/commit/9337e3834e9a101f1057f8da22c2fa91aca68200))

## [0.4.0](https://github.com/launchdarkly/openfeature-ruby-server/compare/0.3.1...0.4.0) (2026-11-17)


### Features

* add overrideAffected to flag metadata ([#45](https://github.com/launchdarkly/openfeature-ruby-server/issues/45)) ([8ae500c](https://github.com/launchdarkly/openfeature-ruby-server/commit/8ae500c2c11c46a8284368e19869679b91ec70ad))

## [0.3.1](https://github.com/launchdarkly/openfeature-ruby-server/compare/0.3.0...0.3.1) (2026-10-29)


### Bug Fixes

* Allow openfeature-sdk 0.7 and 0.8 ([#38](https://github.com/launchdarkly/openfeature-ruby-server/issues/38)) ([4040bce](https://github.com/launchdarkly/openfeature-ruby-server/commit/4040bce73a10f49ec1c21f31987fd20d4299646a))
* Require launchdarkly-server-sdk 8.19 so data source failures stay recoverable ([#42](https://github.com/launchdarkly/openfeature-ruby-server/issues/42)) ([53f8e8b](https://github.com/launchdarkly/openfeature-ruby-server/commit/53f8e8b66c977726b5e82ced53b4732300b7dd11))

## [0.3.0](https://github.com/launchdarkly/openfeature-ruby-server/compare/0.2.0...0.3.0) (2026-08-25)


### Features

* Emit provider events from LaunchDarkly client status ([#29](https://github.com/launchdarkly/openfeature-ruby-server/issues/29)) ([1b53b0c](https://github.com/launchdarkly/openfeature-ruby-server/commit/1b53b0c08165efdc29e2504e56b0be651bd3f6e7))
* Populate OpenFeature flag metadata from the evaluation reason ([#31](https://github.com/launchdarkly/openfeature-ruby-server/issues/31)) ([e6ef78a](https://github.com/launchdarkly/openfeature-ruby-server/commit/e6ef78aafc480de7b61b5ed00d41c6adafe532f3))
* Report provider name and version to LaunchDarkly ([#30](https://github.com/launchdarkly/openfeature-ruby-server/issues/30)) ([c5dd94d](https://github.com/launchdarkly/openfeature-ruby-server/commit/c5dd94dd09a70f7d10f4dcd5a907f9e1db43a046))
* Support OpenFeature tracking ([#27](https://github.com/launchdarkly/openfeature-ruby-server/issues/27)) ([709f52d](https://github.com/launchdarkly/openfeature-ruby-server/commit/709f52d73ffaf5144f45eec92101abc77f4a93f5))
* Support provider initialization and shutdown ([#28](https://github.com/launchdarkly/openfeature-ruby-server/issues/28)) ([27df803](https://github.com/launchdarkly/openfeature-ruby-server/commit/27df80355abac7e3ed18a3549da5f178f1a47234))

## [0.2.0](https://github.com/launchdarkly/openfeature-ruby-server/compare/0.1.0...0.2.0) (2026-04-02)


### Features

* Update to 0.6.x openfeature-sdk. ([#16](https://github.com/launchdarkly/openfeature-ruby-server/issues/16)) ([31e7222](https://github.com/launchdarkly/openfeature-ruby-server/commit/31e7222251e33a2fc7e7378d8734f0f09e6090c4))

## 0.1.0 (2024-08-05)


### Features

* Add initial implementation of provider ([#1](https://github.com/launchdarkly/openfeature-ruby-server/issues/1)) ([7550e14](https://github.com/launchdarkly/openfeature-ruby-server/commit/7550e14d94f6a70b0087ba9801dfbfe93c1b374d))

## Changelog
