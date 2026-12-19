// OpenList was replaced by standard WebDAV. This file stays as a deprecated
// compatibility shim for code that still imports the old path.
export 'sources/webdav_source.dart';

import 'sources/webdav_source.dart';

@Deprecated('OpenList was replaced by WebDAV; use WebDavSource.')
typedef OpenListSource = WebDavSource;
