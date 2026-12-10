import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase/supabase_bootstrap.dart';

/// Abstraction for picking and uploading a student's profile photo.
abstract class ProfilePhotoService {
  /// Lets the user pick an image from gallery and returns a URL/path to store.
  /// Returns `null` if the user cancels selection.
  Future<String?> pickAndUploadProfilePhoto({required String uid});
}

/// Uploads picked profile images to Supabase Storage bucket `avatars`.
class SupabaseStoragePhotoService implements ProfilePhotoService {
  SupabaseStoragePhotoService({
    ImagePicker? picker,
    SupabaseClient? client,
  }) : _picker = picker ?? ImagePicker(),
       _client = client ?? SupabaseBootstrap.client;

  final ImagePicker _picker;
  final SupabaseClient _client;

  @override
  Future<String?> pickAndUploadProfilePhoto({required String uid}) async {
    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 720,
      maxHeight: 720,
      imageQuality: 85,
    );
    if (picked == null) return null;

    final bytes = await picked.readAsBytes();
    final objectPath = '$uid/profile_photo.jpg';
    await _client.storage.from('avatars').uploadBinary(
      objectPath,
      bytes,
      fileOptions: const FileOptions(
        upsert: true,
        contentType: 'image/jpeg',
      ),
    );
    final publicUrl = _client.storage.from('avatars').getPublicUrl(objectPath);
    return '$publicUrl?v=${DateTime.now().millisecondsSinceEpoch}';
  }
}

/// Uploads picked profile images to Firebase Storage at `users/<uid>/profile_photo.jpg`.
class FirebaseStoragePhotoService implements ProfilePhotoService {
  FirebaseStoragePhotoService({
    ImagePicker? picker,
    FirebaseStorage? storage,
  }) : _picker = picker ?? ImagePicker(),
       _storage = storage ?? FirebaseStorage.instance;

  final ImagePicker _picker;
  final FirebaseStorage _storage;

  @override
  Future<String?> pickAndUploadProfilePhoto({required String uid}) async {
    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 720,
      maxHeight: 720,
      imageQuality: 85,
    );
    if (picked == null) return null;

    final bytes = await picked.readAsBytes();
    final ref = _storage.ref('users/$uid/profile_photo.jpg');
    final task = await ref.putData(
      bytes,
      SettableMetadata(contentType: 'image/jpeg'),
    );
    return task.ref.getDownloadURL();
  }
}

