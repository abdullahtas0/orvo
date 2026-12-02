import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/common.dart';
import 'package:integration_test/integration_test.dart';

/// Initializes the integration test binding so that failures are readable
/// in profile and release builds too.
///
/// The binding records a failure as `FlutterErrorDetails.toString()`, whose
/// text is built only when assertions are enabled: in profile and release
/// the driver prints "Instance of 'FlutterErrorDetails'" (native) or
/// nothing (web) instead of the failed expectation. This records the
/// exception text and stack trace instead.
IntegrationTestWidgetsFlutterBinding initIntegrationTest() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // Text entry in profile and release builds (flutter/flutter#161417).
  binding.testTextInput.register();
  final reportBinding = reportTestException;
  reportTestException = (FlutterErrorDetails details, String description) {
    reportBinding(details, description);
    binding.results[description] = Failure(
      description,
      '${details.exceptionAsString()}\n${details.stack}',
    );
  };
  return binding;
}
