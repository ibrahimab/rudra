/// Incremental scope-guided filesystem traversal.
///
/// Provides traversal orchestration, mandatory filesystem
/// policies, cooperative cancellation and bounded coverage
/// accounting independently of application scan lifecycles.
library;

export 'src/filesystem_traversal.dart';

export 'src/coverage/traversal_coverage.dart';
export 'src/coverage/traversal_exclusion.dart';

export 'src/execution/traversal_cancellation.dart';
export 'src/execution/traversal_disposal_exception.dart';
export 'src/execution/traversal_observation_consumer.dart';
export 'src/execution/traversal_result.dart';

export 'src/policies/entry_traversal_policy.dart';
export 'src/policies/filesystem_boundary_policy.dart';
export 'src/policies/traversal_policy.dart';
export 'src/policies/traversal_resource_budget.dart';
