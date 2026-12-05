import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'package:simplpos_cashier/core/values.dart';

class WindowsUpdate {
  const WindowsUpdate._(this.version, this.installer, this.sha256);

  static const _feedUrl = String.fromEnvironment('SIMPLPOS_UPDATE_FEED');
  static const _version = String.fromEnvironment('SIMPLPOS_VERSION');
  static const _publisher = String.fromEnvironment('SIMPLPOS_UPDATE_PUBLISHER');
  static const _manifestLimit = 16 * 1024;
  static const _installerLimit = 200 * 1024 * 1024;
  static final _digestPattern = RegExp(r'^[0-9a-f]{64}$');

  final String version;
  final Uri installer;
  final String sha256;

  static final _feed = Uri.tryParse(_feedUrl);

  static bool get enabled =>
      Platform.isWindows &&
      _feed?.scheme == 'https' &&
      _feed!.host.isNotEmpty &&
      _feed!.userInfo.isEmpty &&
      !_feed!.hasQuery &&
      !_feed!.hasFragment &&
      _versionParts(_version) != null &&
      _digestPattern.hasMatch(_publisher);

  static List<int>? _versionParts(String value) {
    if (!RegExp(
      r'^(0|[1-9][0-9]{0,4})(\.(0|[1-9][0-9]{0,4})){2}$',
    ).hasMatch(value)) {
      return null;
    }
    final parts = value.split('.').map(int.parse).toList();
    return parts.every((part) => part <= 65535) ? parts : null;
  }

  static WindowsUpdate? fromManifest(
    Map<String, dynamic> manifest, {
    required Uri feed,
    required String currentVersion,
  }) {
    final version = manifest['version'];
    final file = manifest['installer'];
    final digest = manifest['sha256'];
    if (version is! String ||
        file != 'SimplPOS-Kassa-API-$version-Setup-x64.exe' ||
        digest is! String ||
        !_digestPattern.hasMatch(digest)) {
      throw const FormatException('Invalid Windows update manifest.');
    }
    final candidate = _versionParts(version);
    final current = _versionParts(currentVersion);
    if (candidate == null || current == null) {
      throw const FormatException('Invalid Windows release version.');
    }
    for (var index = 0; index < candidate.length; index++) {
      if (candidate[index] < current[index]) return null;
      if (candidate[index] > current[index]) {
        return WindowsUpdate._(version, feed.resolve(file as String), digest);
      }
    }
    return null;
  }

  static Future<WindowsUpdate?> check() async {
    if (!enabled) return null;
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in _download(_feed!, _manifestLimit)) {
      bytes.add(chunk);
    }
    final manifest = jsonDecode(utf8.decode(bytes.takeBytes()));
    if (manifest is! Map<String, dynamic>) {
      throw const FormatException('Invalid Windows update manifest.');
    }
    return fromManifest(manifest, feed: _feed!, currentVersion: _version);
  }

  static Stream<List<int>> _download(Uri uri, int limit) async* {
    const timeout = Duration(seconds: 20);
    final client = Dio(
      BaseOptions(
        connectTimeout: timeout,
        receiveTimeout: timeout,
        followRedirects: false,
        validateStatus: (_) => true,
      ),
    );
    try {
      final response = await client
          .getUri<ResponseBody>(
            uri,
            options: Options(responseType: ResponseType.stream),
          )
          .timeout(timeout);
      final body = response.data;
      final size = int.tryParse(
        response.headers.value(Headers.contentLengthHeader) ?? '',
      );
      if (response.statusCode != HttpStatus.ok ||
          body == null ||
          (size != null && size > limit)) {
        throw const HttpException('Update download failed.');
      }
      var received = 0;
      await for (final chunk in body.stream.timeout(timeout)) {
        received += chunk.length;
        if (received > limit) {
          throw const HttpException('Update exceeds the size limit.');
        }
        yield chunk;
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<void> install() async {
    final directory = await Directory.systemTemp.createTemp('simplpos-update-');
    final file = File('${directory.path}\\Setup.exe');
    try {
      await _download(installer, _installerLimit).pipe(file.openWrite());
      final windows = Platform.environment['SystemRoot'] ?? r'C:\Windows';
      final encoded = ByteData(_installScript.length * 2);
      for (var index = 0; index < _installScript.length; index++) {
        encoded.setUint16(
          index * 2,
          _installScript.codeUnitAt(index),
          Endian.little,
        );
      }
      final process = await Process.start(
        '$windows\\System32\\WindowsPowerShell\\v1.0\\powershell.exe',
        [
          '-NoProfile',
          '-NonInteractive',
          '-WindowStyle',
          'Hidden',
          '-EncodedCommand',
          base64Encode(encoded.buffer.asUint8List()),
        ],
        environment: {
          'SIMPLPOS_SETUP_PATH': file.path,
          'SIMPLPOS_SETUP_HASH': sha256,
          'SIMPLPOS_SETUP_PUBLISHER': _publisher,
          'SIMPLPOS_SETUP_VERSION': version,
        },
      );
      final output = process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      final errors = process.stderr.drain<void>();
      if (await output.firstWhere(
            (line) => line == 'started',
            orElse: () => '',
          ) !=
          'started') {
        await errors;
        throw const PosError(
          'Yangilanishni tekshirish yoki ishga tushirish amalga oshmadi.',
        );
      }
      exit(0);
    } finally {
      if (await directory.exists()) await directory.delete(recursive: true);
    }
  }

  // Keep the file open without write or delete sharing through the launch.
  static const _installScript = r'''
$ErrorActionPreference = 'Stop'
$path = $env:SIMPLPOS_SETUP_PATH
try {
    $lock = [IO.File]::Open($path, 'Open', 'Read', 'Read')
    try {
        if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $env:SIMPLPOS_SETUP_HASH) {
            throw 'Installer SHA-256 mismatch'
        }
        $signature = Get-AuthenticodeSignature -LiteralPath $path
        if ($signature.Status -ne 'Valid') { throw 'Invalid installer signature' }
        $publisher = [BitConverter]::ToString(
            [Security.Cryptography.SHA256]::Create().ComputeHash($signature.SignerCertificate.RawData)
        ).Replace('-', '')
        if ($publisher -ne $env:SIMPLPOS_SETUP_PUBLISHER) { throw 'Wrong installer publisher' }
        $info = [Diagnostics.FileVersionInfo]::GetVersionInfo($path)
        $version = '{0}.{1}.{2}' -f $info.FileMajorPart, $info.FileMinorPart, $info.FileBuildPart
        if ($version -ne $env:SIMPLPOS_SETUP_VERSION) { throw 'Wrong installer version' }
        $setup = Start-Process -FilePath $path -Verb RunAs -PassThru
        [Console]::WriteLine('started')
    } finally {
        $lock.Dispose()
    }
    $setup.WaitForExit()
} finally {
    Remove-Item -LiteralPath $path -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath ([IO.Path]::GetDirectoryName($path)) -ErrorAction SilentlyContinue
}
''';
}
