// OpenList was replaced by standard WebDAV. This file stays as a deprecated
// compatibility shim for code that still imports the old path.
export 'source_exception.dart';
export 'sources/webdav_client.dart' show WebDavAddress, WebDavClient, WebDavEntry;
export 'sources/webdav_source.dart' show WebDavSource;

import 'source_exception.dart';
import 'sources/webdav_client.dart';

@Deprecated('OpenList was replaced by WebDAV; use SourceException.')
typedef OpenListException = SourceException;

@Deprecated('OpenList was replaced by WebDAV; use WebDavAddress.')
typedef OpenListAddress = WebDavAddress;

@Deprecated('OpenList was replaced by WebDAV; use WebDavEntry.')
typedef OpenListEntry = WebDavEntry;
