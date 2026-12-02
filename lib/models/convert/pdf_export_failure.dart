import 'package:in_sreerajp_imgvidgal/core/errors/app_exception.dart';

/// Thrown when none of the chosen photos could be read, so there is no page
/// to put in the document.
///
/// Lives in models, not in the service, so the PDF screen can show its own
/// message for it without importing a service (G46).
final class PdfNothingReadableException extends FeatureException {
  const PdfNothingReadableException(super.message, {super.cause});
}
