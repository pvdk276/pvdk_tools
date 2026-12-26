class ChatFile {
  ChatFile.fromJson(Map<String, dynamic> j)
    : kind = j['kind'] as String,
      name = j['name'] as String,
      size = j['size'] as int,
      thumb = j['thumb'] == true,
      width = j['width'] as int?,
      height = j['height'] as int?;

  /// image | video | file (máy chủ xét theo nội dung tệp).
  final String kind;
  final String name;
  final int size;
  final bool thumb;
  final int? width;
  final int? height;
}

class ChatLocation {
  ChatLocation.fromJson(Map<String, dynamic> j)
    : lat = (j['lat'] as num).toDouble(),
      lng = (j['lng'] as num).toDouble(),
      accuracy = (j['accuracy'] as num).round(),
      at = DateTime.fromMillisecondsSinceEpoch(j['at'] as int),
      liveUntil = j['live_until'] == null ? null : DateTime.fromMillisecondsSinceEpoch(j['live_until'] as int);

  final double lat;
  final double lng;
  final int accuracy;
  final DateTime at;

  /// Khác null: chia sẻ trực tiếp đến thời điểm này (dừng sớm thì là lúc dừng).
  final DateTime? liveUntil;

  bool get isLive => liveUntil?.isAfter(DateTime.now()) ?? false;
}

class ChatMessage {
  ChatMessage.fromJson(Map<String, dynamic> j)
    : id = j['id'] as int,
      thread = j['thread'] as String,
      clientId = j['client_id'] as String,
      userId = j['user_id'] as int,
      userName = j['user_name'] as String? ?? '',
      mine = j['mine'] == true,
      body = j['body'] as String? ?? '',
      at = DateTime.fromMillisecondsSinceEpoch(j['at'] as int),
      file = j['file'] == null ? null : ChatFile.fromJson(j['file'] as Map<String, dynamic>),
      location = j['location'] == null ? null : ChatLocation.fromJson(j['location'] as Map<String, dynamic>);

  final int id;
  final String thread;
  final String clientId;
  final int userId;
  final String userName;
  final bool mine;
  final String body;
  final DateTime at;
  final ChatFile? file;
  final ChatLocation? location;

  String get summary => body.isNotEmpty
      ? body
      : location != null
      ? (location!.liveUntil == null ? '📍 Vị trí' : '📍 Vị trí trực tiếp')
      : switch (file?.kind) {
          'image' => '📷 Hình ảnh',
          'video' => '🎬 Video',
          _ => '📎 ${file?.name ?? 'Tệp'}',
        };
}

/// Cuộc trò chuyện: cả gia đình (`f…`) hoặc riêng với một người (`u…`).
class ChatThread {
  ChatThread.fromJson(Map<String, dynamic> j)
    : key = j['key'] as String,
      name = j['name'] as String,
      members = j['members'] as int,
      last = j['last'] == null ? null : ChatMessage.fromJson(j['last'] as Map<String, dynamic>),
      unread = j['unread'] as int;

  final String key;
  final String name;
  final int members;
  ChatMessage? last;
  int unread;

  bool get group => key.startsWith('f');
}

/// Tin đang gửi từ máy này.
class Outgoing {
  Outgoing(this.thread, this.clientId, {this.body = '', this.path, this.name = '', this.size = 0});

  final String thread;
  final String clientId;
  final String body;
  final String? path;
  final String name;
  final int size;
  int sent = 0;
  String? error;
  bool canceled = false;
}
