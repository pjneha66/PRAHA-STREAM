import 'native_bridge.dart';

class TelegramChatInfo {
  final String id;
  final String title;
  final String kind;

  const TelegramChatInfo({required this.id, required this.title, required this.kind});

  static TelegramChatInfo? tryFromJson(Map<String, dynamic> json) {
    final id = '${json['id'] ?? ''}';
    if (id.isEmpty) return null;
    return TelegramChatInfo(id: id, title: '${json['title'] ?? ''}', kind: '${json['kind'] ?? ''}');
  }
}

class TelegramAccountState {
  final String state;
  final bool busy;
  final String? error;
  final List<TelegramChatInfo> chats;

  const TelegramAccountState({required this.state, this.busy = false, this.error, this.chats = const []});

  static TelegramAccountState fromJson(Map<String, dynamic>? json) {
    if (json == null) return const TelegramAccountState(state: 'unsupported');
    final chats = <TelegramChatInfo>[];
    if (json['chats'] is List) {
      for (final entry in json['chats'] as List) {
        if (entry is Map) {
          final chat = TelegramChatInfo.tryFromJson(Map<String, dynamic>.from(entry));
          if (chat != null) chats.add(chat);
        }
      }
    }
    final error = json['error'];
    return TelegramAccountState(
      state: '${json['state'] ?? 'unsupported'}',
      busy: json['busy'] == true,
      error: error == null || '$error'.isEmpty ? null : '$error',
      chats: chats,
    );
  }
}

class TelegramAccountVideo {
  final String chat;
  final String message;
  final String title;
  final double duration;
  final String? poster;

  const TelegramAccountVideo({
    required this.chat,
    required this.message,
    required this.title,
    this.duration = 0,
    this.poster,
  });

  static TelegramAccountVideo? tryFromJson(Map<String, dynamic> json) {
    final message = '${json['message'] ?? ''}';
    if (message.isEmpty) return null;
    return TelegramAccountVideo(
      chat: '${json['chat'] ?? ''}',
      message: message,
      title: '${json['title'] ?? 'Video'}',
      duration: (json['duration'] as num?)?.toDouble() ?? 0,
      poster: json['poster'] as String?,
    );
  }

  String get durationLabel {
    final total = duration.round();
    return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}';
  }
}

class TelegramAccountPage {
  final List<TelegramAccountVideo> videos;
  final String before;

  const TelegramAccountPage({this.videos = const [], this.before = '0'});
}

/// TDLib Telegram account sign-in and chat video streaming, over the native
/// `telegramAccount*` bridge methods (the same bridge the full app uses).
class TelegramAccountService {
  TelegramAccountService._();

  static Future<TelegramAccountState> status(String profileId) async {
    final json = await NativeBridge.invokeObject('telegramAccountStatus', [profileId]);
    return TelegramAccountState.fromJson(json);
  }

  static Future<TelegramAccountState> credentials(String profileId, String apiId, String apiHash) async {
    final json = await NativeBridge.invokeObject('telegramAccountCredentials', [profileId, apiId, apiHash]);
    return TelegramAccountState.fromJson(json);
  }

  static Future<TelegramAccountState> auth(String profileId, String action, [String value = '']) async {
    final json = await NativeBridge.invokeObject('telegramAccountAuth', [profileId, action, value]);
    return TelegramAccountState.fromJson(json);
  }

  static Future<TelegramAccountPage> videos(String profileId, String target, {String before = '', String search = ''}) async {
    final json = await NativeBridge.invokeObject('telegramAccountVideos', [profileId, target, before, search]);
    if (json == null) return const TelegramAccountPage();
    final videos = <TelegramAccountVideo>[];
    if (json['videos'] is List) {
      for (final entry in json['videos'] as List) {
        if (entry is Map) {
          final video = TelegramAccountVideo.tryFromJson(Map<String, dynamic>.from(entry));
          if (video != null) videos.add(video);
        }
      }
    }
    return TelegramAccountPage(videos: videos, before: '${json['before'] ?? '0'}');
  }

  static Future<void> play(String profileId, String chat, String message) async {
    await NativeBridge.invoke('telegramAccountPlay', [profileId, chat, message]);
  }

  /// Resolves a chat video to the `hikari-td://` URI the Flutter player's
  /// Media3 view reads (null when the video is unavailable).
  static Future<String?> resolve(String profileId, String chat, String message) async {
    final json = await NativeBridge.invokeObject('telegramAccountResolve', [profileId, chat, message]);
    final uri = '${json?['uri'] ?? ''}';
    return uri.isEmpty ? null : uri;
  }
}
