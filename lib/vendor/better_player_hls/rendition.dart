// MODIFIED LOCALLY: upstream Better Player imports were rewritten for this vendored app copy.
import 'format.dart';

class Rendition {
  Rendition({
    required this.format,
    required this.groupId,
    required this.name,
    this.url,
  });

  /// The rendition's url, or null if the tag does not have a URI attribute.
  final Uri? url;

  /// Format information associated with this rendition.
  final Format format;

  /// The group to which this rendition belongs.
  final String? groupId;

  /// The name of the rendition.
  final String? name;
}
