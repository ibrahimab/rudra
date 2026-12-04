/// Portable filesystem observation and inspection issue contracts.
///
/// Observations represent immutable filesystem facts and failures.
/// They neither own native traversal resources nor authorize
/// filesystem modifications.
library;

export 'src/filesystem_observation.dart';
export 'src/inspection_issue.dart';
