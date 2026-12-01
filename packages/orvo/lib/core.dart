/// orvo without Flutter: definitions, the container and errors.
///
/// Use this in pure Dart code (servers, CLIs, tests that run on dart2js).
/// Flutter apps import `package:orvo/orvo.dart`, which includes it.
library;

export 'src/api/container.dart' show OrvoContainer, Ref;
export 'src/api/defs.dart'
    show DerivedDef, NodeDef, Override, StateDef, derived, state;
export 'src/core/errors.dart'
    show
        CycleError,
        DisposedNodeError,
        EffectErrors,
        EffectLoopError,
        MissingScopeError,
        OrvoError,
        WriteDuringComputeError;
