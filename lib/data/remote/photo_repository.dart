import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SelectedPhoto {
  const SelectedPhoto(this.bytes, this.extension, this.contentType);
  final Uint8List bytes;
  final String extension, contentType;
  static const maxBytes = 5 * 1024 * 1024;
  static const processorMaxBytes = 12 * 1024 * 1024;

  static SelectedPhoto fromBytes(Uint8List bytes, {int limit = maxBytes}) {
    if (bytes.isEmpty || bytes.length > limit) {
      throw FormatException(
        'Escolha uma foto válida de até ${limit ~/ (1024 * 1024)} MB.',
      );
    }
    if (bytes.length >= 3 &&
        bytes[0] == 255 &&
        bytes[1] == 216 &&
        bytes[2] == 255) {
      return SelectedPhoto(bytes, 'jpg', 'image/jpeg');
    }
    if (bytes.length >= 8 &&
        bytes[0] == 137 &&
        bytes[1] == 80 &&
        bytes[2] == 78 &&
        bytes[3] == 71 &&
        bytes[4] == 13 &&
        bytes[5] == 10 &&
        bytes[6] == 26 &&
        bytes[7] == 10) {
      return SelectedPhoto(bytes, 'png', 'image/png');
    }
    if (bytes.length >= 12 &&
        String.fromCharCodes(bytes.take(4)) == 'RIFF' &&
        String.fromCharCodes(bytes.skip(8).take(4)) == 'WEBP') {
      return SelectedPhoto(bytes, 'webp', 'image/webp');
    }
    throw const FormatException(
      'Formato não suportado. Escolha uma foto JPG, PNG ou WebP.',
    );
  }
}

class PhotoRepository {
  PhotoRepository(
    this.client, {
    ImagePicker? picker,
    this.processingUrl = '',
    http.Client? httpClient,
  }) : picker = picker ?? ImagePicker(),
       _httpClient = httpClient;
  final SupabaseClient client;
  final ImagePicker picker;
  final String processingUrl;
  final http.Client? _httpClient;
  static const bucket = 'menu-photos';
  static const configuredServiceUrl = String.fromEnvironment(
    'PHOTO_SERVICE_URL',
  );

  bool get usesProcessor => processingUrl.trim().isNotEmpty;

  Future<SelectedPhoto?> pick() async {
    final file = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: usesProcessor ? null : 1200,
      maxHeight: usesProcessor ? null : 1200,
      imageQuality: usesProcessor ? null : 75,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    final limit = usesProcessor
        ? SelectedPhoto.processorMaxBytes
        : SelectedPhoto.maxBytes;
    if (await file.length().timeout(const Duration(seconds: 15)) > limit) {
      throw FormatException(
        'Escolha uma foto de até ${limit ~/ (1024 * 1024)} MB.',
      );
    }
    return SelectedPhoto.fromBytes(
      await file.readAsBytes().timeout(const Duration(seconds: 15)),
      limit: limit,
    );
  }

  Future<String> upload(SelectedPhoto photo) async {
    final user = client.auth.currentUser;
    if (user == null) {
      throw const FormatException('Entre novamente para enviar a foto.');
    }
    if (usesProcessor) return _process(photo);
    final random = Random.secure();
    final token = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final path = '${user.id}/$token.${photo.extension}';
    await client.storage
        .from(bucket)
        .uploadBinary(
          path,
          photo.bytes,
          fileOptions: FileOptions(
            contentType: photo.contentType,
            cacheControl: '31536000',
          ),
        )
        .timeout(const Duration(seconds: 45));
    return client.storage.from(bucket).getPublicUrl(path);
  }

  Future<String> _process(SelectedPhoto photo) async {
    final session = client.auth.currentSession;
    if (session == null) {
      throw const FormatException('Entre novamente para enviar a foto.');
    }
    final base = processingUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    final endpoint = Uri.parse('$base/v1/photos');
    final post = _httpClient?.post ?? http.post;
    final http.Response response;
    try {
      response = await post(
        endpoint,
        headers: {
          'Authorization': 'Bearer ${session.accessToken}',
          'Content-Type': photo.contentType,
        },
        body: photo.bytes,
      ).timeout(const Duration(seconds: 45));
    } on http.ClientException {
      throw const FormatException(
        'Microsserviço de fotos indisponível. Confira se ele está rodando.',
      );
    }
    final Object? data;
    try {
      data = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const FormatException(
        'O microsserviço retornou uma resposta inválida.',
      );
    }
    if (data case {'url': final String url} when response.statusCode == 201) {
      return url;
    }
    if (data case {'error': final String error}) {
      throw FormatException(error);
    }
    throw const FormatException('Não foi possível processar a foto.');
  }
}
