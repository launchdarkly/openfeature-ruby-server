# LaunchDarkly OpenFeature provider for the Server-Side SDK for Ruby

[![Gem Version](https://badge.fury.io/rb/launchdarkly-openfeature-server-sdk.svg)](http://badge.fury.io/rb/launchdarkly-openfeature-server-sdk)

[![Run CI](https://github.com/launchdarkly/openfeature-ruby-server/actions/workflows/ci.yml/badge.svg)](https://github.com/launchdarkly/openfeature-ruby-server/actions/workflows/ci.yml)
[![RubyDoc](https://img.shields.io/static/v1?label=docs+-+all+versions&message=reference&color=00add8)](https://www.rubydoc.info/gems/launchdarkly-openfeature-server-sdk)
[![GitHub Pages](https://img.shields.io/static/v1?label=docs+-+latest&message=reference&color=00add8)](https://launchdarkly.github.io/openfeature-ruby-server)

This provider allows for using LaunchDarkly with the OpenFeature SDK for Ruby.

This provider is designed primarily for use in multi-user systems such as web servers and applications. It follows the server-side LaunchDarkly model for multi-user contexts. It is not intended for use in desktop and embedded systems applications.

> [!WARNING]
> This is a beta version. The API is not stabilized and may introduce breaking changes.

> [!NOTE]
> This OpenFeature provider uses production versions of the LaunchDarkly SDK, which adhere to our standard [versioning policy](https://docs.launchdarkly.com/sdk/concepts/versioning).

# LaunchDarkly overview

[LaunchDarkly](https://www.launchdarkly.com) is a feature management platform that serves trillions of feature flags daily to help teams build better software, faster. [Get started](https://docs.launchdarkly.com/home/getting-started) using LaunchDarkly today!

[![Twitter Follow](https://img.shields.io/twitter/follow/launchdarkly.svg?style=social&label=Follow&maxAge=2592000)](https://twitter.com/intent/follow?screen_name=launchdarkly)

## Supported Ruby versions

While this version of the LaunchDarkly provider requires Ruby 3.4 or later (or JRuby 10.0 or later), you should use the latest patched version of a supported Ruby or JRuby release.

## Feature matrix

This matrix mirrors the [feature matrix of the OpenFeature SDK for Ruby](https://github.com/open-feature/ruby-sdk#-features) and describes what this provider supports. Rows which are not supported state whether the limitation comes from the OpenFeature Ruby SDK or from the provider.

| Status | Feature                         | Notes                                                                                                                                                                                                                    |
|--------|---------------------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| ✅      | Providers                       | Evaluates boolean, string, integer, float, number, and object flags through the LaunchDarkly Ruby SDK.                                                                                                                    |
| ✅      | Targeting                       | The `EvaluationContext` is converted to a LaunchDarkly single or multi-context. See [OpenFeature Specific Considerations](#openfeature-specific-considerations).                                                          |
| ✅      | Hooks                           | Hooks are registered on the OpenFeature API and client; the provider requires no additional support and its results are visible to hooks, including [flag metadata](#flag-metadata).                                      |
| ✅      | Logging                         | The provider logs through the logger of the `LaunchDarkly::Config` it is given.                                                                                                                                           |
| ✅      | Domains                         | Domains bind clients to providers in the OpenFeature SDK; a separate provider instance may be registered per domain. The provider is not domain-scoped, so one instance may also be bound to several domains, which then share its LaunchDarkly client. |
| ⚠️      | Eventing                        | LaunchDarkly data source status changes are emitted as `PROVIDER_READY`, `PROVIDER_STALE`, and `PROVIDER_ERROR`; an update that does not change the provider status is not emitted again. Flag changes are emitted as `PROVIDER_CONFIGURATION_CHANGED` with the changed flag key. Provider gap: the provider relies on the OpenFeature SDK to emit `PROVIDER_READY` or `PROVIDER_ERROR` when `init` completes, which OpenFeature Ruby SDK 0.7.0 deprecates in favor of provider-emitted lifecycle events ([#39](https://github.com/launchdarkly/openfeature-ruby-server/issues/39)). Until then, a data source status change that happens just as `init` completes can be emitted before the OpenFeature SDK's own event, which then sets the provider status; and if a caller's timeout interrupts a `WAIT_INDEFINITELY` `init` after the client has become ready, the provider reports `PROVIDER_ERROR` and stays in that state until the next data source status change. |
| ✅      | Initialization                  | `init` reports whether the LaunchDarkly client became ready within the configured wait time, and waits without a deadline when that wait time is `LaunchDarkly::OpenFeature::Provider::WAIT_INDEFINITELY`; a failure results in the `ERROR` state so that cached or fallback flag data is still evaluated. Since LaunchDarkly Ruby SDK 8.19.0 a rejected SDK key is retried rather than failing permanently, so the client constructor waits the full wait time before initialization fails, and `WAIT_INDEFINITELY` can wait indefinitely. |
| ✅      | Shutdown                        | `shutdown` closes the LaunchDarkly client. A closed client cannot be restarted, so a new provider instance is required afterward.                                                                                        |
| ✅      | Tracking                        | `track` sends a LaunchDarkly custom event for the evaluation context, with the tracking event value and remaining details attached.                                                                                       |
| ✅      | Transaction Context Propagation | Provided by the OpenFeature SDK, which merges the transaction context into the evaluation context before the provider is called; no provider support is required.                                                         |
| ✅      | Extending                       | This provider is itself an extension of the OpenFeature SDK. The underlying LaunchDarkly client is available through `provider.client` for functionality with no OpenFeature equivalent.                                  |
| ✅      | Flag metadata                   | LaunchDarkly evaluation reason details, including `overrideAffected`, are returned as OpenFeature flag metadata. See [Flag Metadata](#flag-metadata).                                                                                 |

<sub>Supported: ✅ | Partially supported: ⚠️ | Not supported: ❌</sub>

## Getting started

### Requisites

Install the library

```shell
$ gem install launchdarkly-openfeature-server-sdk
```

### Usage

```ruby
require 'open_feature/sdk'
require 'ldclient-rb'
require 'ldclient-openfeature'

provider = LaunchDarkly::OpenFeature::Provider.new(
  'sdk-key',
  LaunchDarkly::Config.new,
  5
)

OpenFeature::SDK.configure do |config|
  config.set_provider_and_wait(provider)
end

# Refer to OpenFeature documentation for getting a client and performing evaluations.
```

Refer to the [SDK reference guide](https://docs.launchdarkly.com/sdk/server-side/ruby) for instructions on getting started with using the SDK.

For information on using the OpenFeature client please refer to the [OpenFeature Documentation](https://docs.openfeature.dev/docs/reference/concepts/evaluation-api/).

### Initialization

#### Wait with a timeout (recommended)

The usage example above gives the LaunchDarkly client up to five seconds to become ready. The third argument to `Provider.new` is the wait time in seconds and defaults to `5`. The wait happens in the constructor, not in `set_provider_and_wait`: registration checks whether the client is ready and raises `OpenFeature::SDK::ProviderInitializationError` if it isn't.

Handle that error according to your application's startup needs. If you continue, the client can keep trying to connect in the background. In the meantime, evaluations can use cached flag data when available and otherwise return the fallback values you supply.

#### Wait without a timeout (not recommended)

Pass `WAIT_INDEFINITELY` to defer the wait to `set_provider_and_wait` and remove the startup deadline for the LaunchDarkly client.

> [!WARNING]
> We do not recommend waiting indefinitely. The SDK retries connection failures, including a rejected SDK key, so a network outage or configuration error can prevent your application from starting. See LaunchDarkly's [guidance on indefinite initialization waits](https://launchdarkly.com/docs/sdk/server-side/node-js#promises-and-async).

```ruby
provider = LaunchDarkly::OpenFeature::Provider.new(
  'sdk-key',
  LaunchDarkly::Config.new,
  LaunchDarkly::OpenFeature::Provider::WAIT_INDEFINITELY
)

OpenFeature::SDK.configure do |config|
  config.set_provider_and_wait(provider)
end
```

#### Do not wait

Pass `0` to skip the wait in the constructor and use `set_provider` to register without waiting for OpenFeature initialization. Early evaluations may return the supplied fallback values before initialization completes.

```ruby
provider = LaunchDarkly::OpenFeature::Provider.new(
  'sdk-key',
  LaunchDarkly::Config.new,
  0
)

OpenFeature::SDK.configure do |config|
  config.set_provider(provider)
end
```

## OpenFeature Specific Considerations

LaunchDarkly evaluates contexts, and it can either evaluate a single-context, or a multi-context. When using OpenFeature both single and multi-contexts must be encoded into a single `EvaluationContext`. This is accomplished by looking for an attribute named `kind` in the `EvaluationContext`.

There are 4 different scenarios related to the `kind`:
1. There is no `kind` attribute. In this case the provider will treat the context as a single context containing a "user" kind.
2. There is a `kind` attribute, and the value of that attribute is "multi". This will indicate to the provider that the context is a multi-context.
3. There is a `kind` attribute, and the value of that attribute is a string other than "multi". This will indicate to the provider a single context of the kind specified.
4. There is a `kind` attribute, and the attribute is not a string. In this case the value of the attribute will be discarded, and the context will be treated as a "user". An error message will be logged.

The `kind` attribute should be a string containing only contain ASCII letters, numbers, `.`, `_` or `-`.

The OpenFeature specification allows for an optional targeting key, but LaunchDarkly requires a key for evaluation. A targeting key must be specified for each context being evaluated. It may be specified using either `targeting_key`, as it is in the OpenFeature specification, or `key`, which is the typical LaunchDarkly identifier for the targeting key. If a `targeting_key` and a `key` are specified, then the `targeting_key` will take precedence.

There are several other attributes which have special functionality within a single or multi-context.
- A key of `privateAttributes`. Must be an array of string values. 
- A key of `anonymous`. Must be a boolean value. 
- A key of `name`. Must be a string.

### Examples

#### A single user context

```ruby
context = EvaluationContext(key: "the-key")
```

#### A single context of kind "organization"

```ruby
context = EvaluationContext(key: "org-key", kind: "organization")
```

#### A multi-context containing a "user" and an "organization"

```ruby
attributes = {
    kind: "multi",
    organization: {
        name: "the-org-name",
        key, "my-org-key",
        myCustomAttribute, "myAttributeValue"
    },
    user: {
        key: "my-user-key",
        anonymous, true
    }
}
context = EvaluationContext(**attributes)
```

#### Setting private attributes in a single context

```ruby
attributes = {
    key: "org-key",
    kind: "organization",
    myCustomAttribute: "myAttributeValue",
    privateAttributes: ["myCustomAttribute"]
}

context = EvaluationContext(**attributes)
```

#### Setting private attributes in a multi-context

```ruby
attributes = {
    kind: "organization",
    organization: {
        name: "the-org-name",
        key: "my-org-key",
        # This will ONLY apply to the "organization" attributes.
        privateAttributes: ["myCustomAttribute"],
        # This attribute will be private.
        myCustomAttribute: "myAttributeValue",
    },
    user: [
        key: "my-user-key",
        anonymous = > true,
        # This attribute will not be private.
        myCustomAttribute: "myAttributeValue",
    ]
}

context = EvaluationContext(**attributes)
```

### Flag Metadata

Evaluations include flag metadata for the LaunchDarkly specific parts of the evaluation result which have no OpenFeature equivalent. Each entry is absent when it does not apply to the evaluation.

| Key                 | Type    | Description                                                        |
|---------------------|---------|--------------------------------------------------------------------|
| `variationIndex`    | integer | The index of the returned variation. Absent for default values.    |
| `inExperiment`      | boolean | Present, and `true`, when the evaluation was part of an experiment. |
| `overrideAffected`  | boolean | Present, and `true`, when a flag override affected the evaluation. |
| `ruleIndex`         | integer | The index of the rule that matched.                                |
| `ruleId`            | string  | The identifier of the rule that matched.                           |
| `prerequisiteKey`   | string  | The key of the prerequisite flag that failed.                       |
| `bigSegmentsStatus` | string  | The status of the Big Segments query made during the evaluation.   |

```ruby
details = client.fetch_boolean_details(flag_key: "my-flag", default_value: false)
in_experiment = details.flag_metadata.fetch("inExperiment", false)
```

## Learn more

Check out our [documentation](http://docs.launchdarkly.com) for in-depth instructions on configuring and using LaunchDarkly. You can also head straight to the [complete reference guide for this SDK](https://docs.launchdarkly.com/sdk/server-side/ruby).

The authoritative description of all properties and methods is in the [ruby documentation](https://launchdarkly.github.io/openfeature-ruby-server/).

## Contributing

We encourage pull requests and other contributions from the community. Check out our [contributing guidelines](CONTRIBUTING.md) for instructions on how to contribute to this SDK.

## About LaunchDarkly

* LaunchDarkly is a continuous delivery platform that provides feature flags as a service and allows developers to iterate quickly and safely. We allow you to easily flag your features and manage them from the LaunchDarkly dashboard.  With LaunchDarkly, you can:
    * Roll out a new feature to a subset of your users (like a group of users who opt-in to a beta tester group), gathering feedback and bug reports from real-world use cases.
    * Gradually roll out a feature to an increasing percentage of users, and track the effect that the feature has on key metrics (for instance, how likely is a user to complete a purchase if they have feature A versus feature B?).
    * Turn off a feature that you realize is causing performance problems in production, without needing to re-deploy, or even restart the application with a changed configuration file.
    * Grant access to certain features based on user attributes, like payment plan (eg: users on the ‘gold’ plan get access to more features than users in the ‘silver’ plan). Disable parts of your application to facilitate maintenance, without taking everything offline.
* LaunchDarkly provides feature flag SDKs for a wide variety of languages and technologies. Check out [our documentation](https://docs.launchdarkly.com/sdk) for a complete list.
* Explore LaunchDarkly
    * [launchdarkly.com](https://www.launchdarkly.com/ "LaunchDarkly Main Website") for more information
    * [docs.launchdarkly.com](https://docs.launchdarkly.com/  "LaunchDarkly Documentation") for our documentation and SDK reference guides
    * [apidocs.launchdarkly.com](https://apidocs.launchdarkly.com/  "LaunchDarkly API Documentation") for our API documentation
    * [blog.launchdarkly.com](https://blog.launchdarkly.com/  "LaunchDarkly Blog Documentation") for the latest product updates

