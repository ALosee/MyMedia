class SourceException implements Exception {
  SourceException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class SourceAuthException extends SourceException {
  SourceAuthException(super.message, {super.statusCode});
}

class SourceLinkException extends SourceException {
  SourceLinkException(super.message, {super.statusCode});
}
