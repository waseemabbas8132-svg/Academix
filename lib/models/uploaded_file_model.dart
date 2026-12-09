class UploadedFileModel {
  const UploadedFileModel({
    required this.id,
    required this.filename,
    required this.contentType,
    required this.sizeBytes,
    required this.downloadUrl,
  });

  final String id;
  final String filename;
  final String contentType;
  final int sizeBytes;
  final String downloadUrl;

  factory UploadedFileModel.fromJson(Map<String, dynamic> json) =>
      UploadedFileModel(
        id: json['id'] as String,
        filename: json['filename'] as String,
        contentType: json['content_type'] as String,
        sizeBytes: (json['size_bytes'] as num).toInt(),
        downloadUrl: json['download_url'] as String,
      );
}
