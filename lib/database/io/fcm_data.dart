import 'package:objectbox/objectbox.dart';

/// Legacy ObjectBox entity struct used solely by `lib/generated/objectbox.g.dart`
/// for native ObjectBox → Drift migration and baseline benchmarks.
@Entity()
class FCMData {
  int? id;
  String? projectID;
  String? storageBucket;
  String? apiKey;
  String? firebaseURL;
  String? clientID;
  String? applicationID;

  FCMData({
    this.id,
    this.projectID,
    this.storageBucket,
    this.apiKey,
    this.firebaseURL,
    this.clientID,
    this.applicationID,
  });

  bool get isNull =>
      projectID == null || storageBucket == null || apiKey == null || clientID == null || applicationID == null;
}
