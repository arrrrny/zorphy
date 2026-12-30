/// CLI entry point - exports the entity-creation / CLI API (entity creator,
/// models, project validator, version checker, doctor service, naming utils).
/// Note: this barrel exports `project_validator.dart`, which pulls in `analyzer`,
/// so loading this entrypoint does load analyzer (it is not analyzer-free).
library;

export 'src/cli/entity_creator.dart';
export 'src/cli/models/entity_config.dart';
export 'src/cli/services/import_resolver.dart' show UmbrellaConfig;
export 'src/cli/models/update_result.dart';
export 'src/cli/models/validation_result.dart';
export 'src/cli/models/doctor_result.dart';
export 'src/cli/services/project_validator.dart';
export 'src/cli/services/version_checker.dart';
export 'src/cli/services/doctor_service.dart';
export 'src/utils/naming_utils.dart';
export 'src/version.dart';
