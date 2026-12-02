import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image_picker/image_picker.dart';

import '../../../services/minio_storage_service.dart';
import 'upload_math.dart';

/// Result of one capture. [path] is set as soon as a file exists on the device
/// so a failed upload can still be queued; [url] only after it uploaded.
class PhotoCapture {
  const PhotoCapture({this.path, this.url, this.error});
  final String? path;
  final String? url;
  final String? error;
  bool get cancelled => path == null && url == null && error == null;
  PhotoRef get ref => PhotoRef(path: path, url: url);
}

/// Camera on phones, a file picker on web and Windows. Photos upload to the
/// `pump-uploads` folder, as the old screen did.
Future<PhotoCapture> capturePumpPhoto({
  required String businessId,
  void Function(String path)? onLocalFile,
}) async {
  final storage = MinioStorageService();
  String? path;
  try {
    String? url;
    if (kIsWeb || Platform.isWindows) {
      final result = await FilePicker.platform.pickFiles(type: FileType.image, allowMultiple: false, withData: kIsWeb);
      final file = result?.files.single;
      if (file == null) return const PhotoCapture();
      if (kIsWeb) {
        final bytes = file.bytes;
        if (bytes == null || bytes.isEmpty) return const PhotoCapture();
        url = await storage.uploadBytes(bytes: bytes, filename: file.name, businessId: businessId, folder: 'pump-uploads');
      } else {
        path = file.path;
        if (path == null || path.isEmpty) return const PhotoCapture();
        onLocalFile?.call(path);
        url = await storage.uploadFile(file: File(path), businessId: businessId, folder: 'pump-uploads');
      }
    } else {
      final picked = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 80, maxWidth: 1600);
      if (picked == null) return const PhotoCapture();
      path = picked.path;
      onLocalFile?.call(path);
      url = await storage.uploadFile(file: File(path), businessId: businessId, folder: 'pump-uploads');
    }
    if (url == null || url.isEmpty) {
      final e = storage.lastError;
      return PhotoCapture(path: path, error: (e == null || e.isEmpty) ? 'Saved on this device. It uploads when the connection is back.' : 'Saved on this device. Upload failed: $e');
    }
    return PhotoCapture(path: path, url: url);
  } catch (e) {
    final le = storage.lastError;
    return PhotoCapture(path: path, error: 'Saved on this device. Upload failed: ${(le == null || le.isEmpty) ? e : le}');
  }
}
