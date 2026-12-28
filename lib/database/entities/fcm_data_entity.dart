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

  /// Constructs an [FCMData] from either the nested `google-services.json`
  /// payload returned by the server (`project_info` + `client`) or the flat
  /// map returned by [toMap].
  factory FCMData.fromMap(Map<String, dynamic> json) {
    if (json["project_info"] is Map && json["client"] is List) {
      final projectInfo = Map<String, dynamic>.from(json["project_info"] as Map);
      final client = Map<String, dynamic>.from((json["client"] as List).first as Map);
      final rawClientID = (client["oauth_client"] as List).first["client_id"] as String;
      return FCMData(
        id: (json["ROWID"] ?? json["id"]) as int?,
        projectID: projectInfo["project_id"] as String?,
        storageBucket: projectInfo["storage_bucket"] as String?,
        apiKey: (client["api_key"] as List).first["current_key"] as String?,
        firebaseURL: projectInfo["firebase_url"] as String?,
        clientID: rawClientID.contains("-") ? rawClientID.substring(0, rawClientID.indexOf("-")) : rawClientID,
        applicationID: (client["client_info"] as Map)["mobilesdk_app_id"] as String?,
      );
    }

    return FCMData(
      id: (json["ROWID"] ?? json["id"]) as int?,
      projectID: json["project_id"] as String?,
      storageBucket: json["storage_bucket"] as String?,
      apiKey: json["api_key"] as String?,
      firebaseURL: json["firebase_url"] as String?,
      clientID: json["client_id"] as String?,
      applicationID: json["application_id"] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
    "project_id": projectID,
    "storage_bucket": storageBucket,
    "api_key": apiKey,
    "firebase_url": firebaseURL,
    "client_id": clientID,
    "application_id": applicationID,
  };

  FCMData copyWith({
    int? id,
    String? projectID,
    String? storageBucket,
    String? apiKey,
    String? firebaseURL,
    String? clientID,
    String? applicationID,
  }) {
    return FCMData(
      id: id ?? this.id,
      projectID: projectID ?? this.projectID,
      storageBucket: storageBucket ?? this.storageBucket,
      apiKey: apiKey ?? this.apiKey,
      firebaseURL: firebaseURL ?? this.firebaseURL,
      clientID: clientID ?? this.clientID,
      applicationID: applicationID ?? this.applicationID,
    );
  }

  bool get isNull =>
      projectID == null || storageBucket == null || apiKey == null || clientID == null || applicationID == null;

  @override
  bool operator ==(Object other) =>
      other is FCMData &&
      id == other.id &&
      projectID == other.projectID &&
      storageBucket == other.storageBucket &&
      apiKey == other.apiKey &&
      firebaseURL == other.firebaseURL &&
      clientID == other.clientID &&
      applicationID == other.applicationID;

  @override
  int get hashCode => Object.hash(id, projectID, storageBucket, apiKey, firebaseURL, clientID, applicationID);
}
