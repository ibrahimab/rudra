import 'dart:io' show Platform;

import 'contracts/transport.dart';

/// Registers one available transport implementation and its default platform.
///
/// `id` is a unique implementation key.
/// `default_platform` is the value of [Platform.operatingSystem] where this
/// transport is selected by default, or null for explicit activation.
/// `create` constructs an inactive transport from endpoint options.
/// The factory must acquire no resources and validate the options it accepts.
///
/// Example
///
/// Register MacOsUnixTransport.registration in a TransportRegistry and resolve
/// its default for macos to obtain an inactive native transport.
typedef TransportRegistration = ({
  String id,
  String? default_platform,
  Transport Function(Map<String, String> options) create,
});
