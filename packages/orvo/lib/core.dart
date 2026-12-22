/// orvo without Flutter: definitions, the container and errors.
///
/// Use this in pure Dart code (servers, CLIs, tests that run on dart2js).
/// Flutter apps import `package:orvo/orvo.dart`, which includes it.
library;

export 'src/api/action_result.dart'
    show ActionDone, ActionFailed, ActionResult, ActionSkipped;
export 'src/api/async_value.dart'
    show
        AsyncData,
        AsyncError,
        AsyncIdle,
        AsyncLoading,
        AsyncValue,
        CancelSignal;
export 'src/api/container.dart'
    show
        ActionControls,
        OrvoContainer,
        QueryInvalidation,
        Ref,
        RefDispose,
        RefListen;
export 'src/api/defs.dart'
    show
        ActionDef,
        ActionRef,
        AsyncDerivedDef,
        AsyncFutureDef,
        AsyncRef,
        Concurrency,
        Debounce,
        DerivedDef,
        Family,
        Invalidatable,
        NodeDef,
        NodeDefSelect,
        Override,
        StateDef,
        StateWrite,
        action,
        appLifecycle,
        asyncDerived,
        derived,
        family,
        state,
        stream,
        task;
export 'src/core/errors.dart'
    show
        ActionCancelReason,
        ActionCancelled,
        ActionDuringComputeError,
        CycleError,
        DisposedNodeError,
        EffectErrors,
        EffectLoopError,
        MissingScopeError,
        NestedScopeError,
        OrvoError,
        WriteDuringComputeError;
export 'src/core/lifecycle.dart'
    show
        AppLifecycle,
        LifecycleController,
        LifecycleHook,
        LifecycleHookErrors,
        LifecycleTransition,
        RawLifecycleState;
export 'src/core/observer.dart'
    show
        Cause,
        ComputationFailed,
        EffectRan,
        FailureSource,
        FlushFinished,
        FlushStarted,
        GraphEvent,
        GraphObserver,
        GraphSnapshot,
        NodeChanged,
        NodeComputed,
        NodeCreated,
        NodeDisposed,
        NodeRef,
        NodeSnapshot,
        SourceWritten,
        ValueDescriber,
        describeTypeOnly,
        redactedValue;
export 'src/core/scheduler.dart'
    show FlushScheduler, MicrotaskScheduler, SyncScheduler;
