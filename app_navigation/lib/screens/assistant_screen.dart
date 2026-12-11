import 'dart:async';

import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../core/api.dart';
import '../core/keywords.dart';
import '../core/location.dart';
import '../core/models.dart';
import '../core/nearby_cache.dart';
import '../core/notes.dart';
import '../core/road_tracker.dart';
import '../widgets/common.dart';
import '../widgets/glass.dart';
import '../widgets/open_place.dart';

/// Trợ lý AI: hỏi bằng tiếng Việt (gõ hoặc nói), vd "cây xăng gần nhất", "chỗ đỗ xe quanh đây", "đưa tôi đến Hồ Gươm".
class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key, this.listenOnOpen = false, this.noteMode = false});

  /// Mở là bật micro luôn (vd từ nút "Ghi chú bằng giọng nói").
  final bool listenOnOpen;

  /// Chế độ ghi chú nhanh: mọi câu nói đều là nội dung ghi chú; lưu xong tự đóng.
  final bool noteMode;

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  static const _examples = [
    'Cây xăng gần nhất',
    'Tìm chỗ đỗ xe quanh đây',
    'Trạm dừng nghỉ gần nhất',
    'Đưa tôi đến Hồ Gươm',
    'Ghi chú đoạn đường này hay có ổ gà',
  ];

  final _text = TextEditingController();
  final _scroll = ScrollController();
  final _speech = SpeechToText();
  final _messages = <ChatMessage>[];
  bool _sending = false;
  bool _listening = false;
  bool? _online;

  @override
  void initState() {
    super.initState();
    NavApi.instance.aiOnline().then((v) {
      if (mounted) setState(() => _online = v);
    });
    // Xin vị trí sớm để câu hỏi "gần đây" và ghi chú có tọa độ.
    LocationService.current().ignore();
    if (widget.listenOnOpen) WidgetsBinding.instance.addPostFrameCallback((_) => _toggleMic());
  }

  @override
  void dispose() {
    _session++;
    _watchdog?.cancel();
    if (_speech.statusListener == _onSpeechStatus) _speech.statusListener = null;
    if (_speech.errorListener == _onSpeechError) _speech.errorListener = null;
    _speech.cancel().catchError((_) {});
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send([String? value]) async {
    final q = (value ?? _text.text).trim();
    if (q.isEmpty || _sending) return;
    _text.clear();
    setState(() {
      _messages.add(ChatMessage('user', q));
      _sending = true;
    });
    _toBottom();
    try {
      // Lệnh ghi chú ("ghi chú giúp tôi đoạn đường này hẹp"): lưu ngay trên máy, không cần AI / mạng.
      final local = Notes.parseCommand(q) ?? (widget.noteMode ? q : null);
      if (local != null) {
        final reply = local.isEmpty ? 'Bạn muốn ghi chú gì? Ví dụ: "ghi chú đoạn đường này hay có ổ gà".' : await _saveNote(local);
        if (mounted) setState(() => _messages.add(ChatMessage('assistant', reply)));
        if (widget.noteMode && local.isNotEmpty) {
          // Ghi chú nhanh khi lái: đọc xác nhận xong tự quay lại màn trước.
          Future.delayed(const Duration(seconds: 2), () {
            if (mounted) Navigator.of(context).maybePop();
          });
        }
        return;
      }
      final pos = LocationService.last ?? await LocationService.current().then<dynamic>((p) => p, onError: (_) => null);
      final reply = await NavApi.instance.chat(_messages, lat: pos?.latitude, lng: pos?.longitude);
      // AI nhận ra cách nói khác ("nhớ giúp chỗ này hay ngập") → lưu ghi chú.
      final note = reply.note;
      final text = note != null && note.trim().isNotEmpty ? await _saveNote(note) : reply.content;
      if (!mounted) return;
      setState(() => _messages.add(ChatMessage('assistant', text, places: reply.places)));
    } on ApiException catch (e) {
      final offline = e.network ? await _offlineReply(q) : null;
      if (!mounted) return;
      setState(() => _messages.add(offline ?? ChatMessage('assistant', '$e')));
    } catch (e) {
      if (!mounted) return;
      setState(() => _messages.add(ChatMessage('assistant', '$e')));
    } finally {
      if (mounted) setState(() => _sending = false);
      _toBottom();
    }
  }

  /// Mất mạng: hiểu câu theo từ khóa và dùng kết quả tìm kiếm đã lưu trên máy.
  Future<ChatMessage> _offlineReply(String q) async {
    final code = matchCategory(q);
    final pos = LocationService.last;
    if (code != null && pos != null) {
      final cached = await NearbyCache.instance.load(code, pos.latitude, pos.longitude);
      if (cached != null && cached.items.isNotEmpty) {
        final label = PlaceCategory.all.firstWhere((c) => c.code == code).label.toLowerCase();
        final t = cached.savedAt;
        return ChatMessage(
          'assistant',
          'Đang mất mạng. Đây là các $label đã lưu lúc ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}.',
          places: cached.items.take(8).toList(),
          byKeyword: true,
        );
      }
    }
    return ChatMessage('assistant', 'Đang mất mạng nên chưa tìm được. Bạn vẫn ghi chú được: "ghi chú đoạn này có ổ gà".', byKeyword: true);
  }

  /// Lưu ghi chú tại vị trí hiện tại, trả câu xác nhận.
  Future<String> _saveNote(String text) async {
    try {
      final street = RoadTracker.instance.info?.street;
      final note = await Notes.instance.addHere(text, street: street);
      return 'Đã ghi chú: "${note.text}"${street == null ? ' tại vị trí hiện tại' : ' trên $street'}. '
          'Tôi sẽ nhắc khi bạn đi qua đây.';
    } catch (e) {
      return 'Chưa ghi chú được: $e';
    }
  }

  // ───────────── Micro ─────────────
  // SpeechToText là singleton và initialize() chỉ nhận callback ở lần đầu → mỗi màn phải tự gắn lại listener,
  // nếu không lần mở thứ hai callback vẫn trỏ vào màn đã đóng và nút micro "đứng".
  // Mỗi lần nghe có mã phiên riêng: callback của phiên cũ (đến muộn) bị bỏ qua.

  static const _listenFor = Duration(seconds: 20);
  int _session = 0;
  bool _micBusy = false;
  bool _sentThisSession = false;
  Timer? _watchdog;

  void _onSpeechStatus(String s) {
    if (!mounted || !_listening) return;
    if (s == SpeechToText.doneStatus || s == SpeechToText.notListeningStatus) _endListening(send: true);
  }

  void _onSpeechError(SpeechRecognitionError e) {
    if (!mounted || !_listening) return;
    final heard = _text.text.trim().isNotEmpty;
    _endListening(send: heard);
    if (!heard) {
      final noSpeech = e.errorMsg == 'error_no_match' || e.errorMsg == 'error_speech_timeout';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(noSpeech ? 'Không nghe rõ — bấm micro và nói lại.' : 'Micro lỗi (${e.errorMsg}) — bấm để thử lại.'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  /// Kết thúc phiên nghe (một lần duy nhất), có câu thì gửi.
  void _endListening({required bool send}) {
    _watchdog?.cancel();
    if (!mounted) return;
    if (_listening) setState(() => _listening = false);
    if (send && !_sentThisSession && _text.text.trim().isNotEmpty) {
      _sentThisSession = true;
      _send();
    }
  }

  Future<void> _toggleMic() async {
    if (_micBusy) return;
    if (_listening) {
      // Dừng tay: gửi luôn những gì đã nghe, không chờ máy trả trạng thái.
      _session++;
      _endListening(send: true);
      await _speech.stop().catchError((_) {});
      return;
    }
    _micBusy = true;
    try {
      final ok = await _speech.initialize(onStatus: _onSpeechStatus, onError: _onSpeechError);
      _speech
        ..statusListener = _onSpeechStatus
        ..errorListener = _onSpeechError;
      if (!mounted) return;
      if (!ok) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Không dùng được micro. Kiểm tra quyền micro trong Cài đặt.')));
        return;
      }
      // Phiên trước còn treo (máy chưa trả "done") → hủy hẳn rồi mới nghe lại, tránh lỗi "busy".
      if (_speech.isListening) await _speech.cancel();
      final session = ++_session;
      _sentThisSession = false;
      _text.clear();
      await _speech.listen(
        onResult: (r) {
          if (!mounted || session != _session) return;
          setState(() => _text.text = r.recognizedWords);
          if (r.finalResult) _endListening(send: true);
        },
        listenOptions: SpeechListenOptions(
          localeId: 'vi_VN',
          partialResults: true,
          cancelOnError: true,
          listenFor: _listenFor,
          pauseFor: const Duration(seconds: 3),
        ),
      );
      if (!mounted) return;
      setState(() => _listening = true);
      // Lưới an toàn: máy không báo kết thúc thì tự dừng.
      _watchdog?.cancel();
      _watchdog = Timer(_listenFor + const Duration(seconds: 4), () {
        if (session != _session || !_listening) return;
        _speech.cancel().catchError((_) {});
        _endListening(send: true);
      });
    } catch (e) {
      if (mounted) {
        setState(() => _listening = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Micro đang bận — đợi một giây rồi bấm lại.'), duration: Duration(seconds: 2)));
      }
      _speech.cancel().catchError((_) {});
    } finally {
      _micBusy = false;
    }
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(widget.noteMode ? 'Ghi chú đoạn đường' : 'Trợ lý'), backgroundColor: cs.surfaceContainerLow),
      body: Column(
        children: [
          if (_online == false)
            MaterialBanner(
              content: const Text(
                'Trợ lý AI đang tạm nghỉ — vẫn hiểu lệnh ngắn: "cây xăng gần nhất", "đi tới Hồ Gươm", "ghi chú đoạn này có ổ gà".',
              ),
              leading: const Icon(Icons.cloud_off_rounded),
              actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Quay lại'))],
            ),
          Expanded(
            child: _messages.isEmpty
                ? _intro(cs)
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    itemCount: _messages.length + (_sending ? 1 : 0),
                    itemBuilder: (_, i) => i == _messages.length ? _typing(cs) : _bubble(_messages[i], cs),
                  ),
          ),
          _inputBar(cs),
        ],
      ),
    );
  }

  Widget _intro(ColorScheme cs) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      Icon(Icons.assistant_navigation, size: 56, color: cs.primary),
      const SizedBox(height: 12),
      Text(
        widget.noteMode ? 'Ghi chú tại vị trí này' : 'Bạn cần tìm gì?',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 6),
      Text(
        widget.noteMode ? 'Nói nội dung ghi chú, vd "đường hẹp", "hay có ổ gà".' : 'Bấm micro và nói, hoặc gõ câu hỏi.',
        textAlign: TextAlign.center,
        style: TextStyle(color: cs.onSurfaceVariant),
      ),
      const SizedBox(height: 20),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          if (!widget.noteMode)
            for (final e in _examples) ActionChip(label: Text(e), onPressed: () => _send(e)),
        ],
      ),
    ],
  );

  Widget _bubble(ChatMessage m, ColorScheme cs) {
    final mine = m.role == 'user';
    return Column(
      crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .8),
          decoration: BoxDecoration(color: mine ? cs.primary : cs.surfaceContainerLowest, borderRadius: BorderRadius.circular(18)),
          child: Text(m.content, style: TextStyle(color: mine ? cs.onPrimary : cs.onSurface, fontSize: 16)),
        ),
        if (m.places.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: SectionCard(
              children: [for (final p in m.places) PlaceTile(place: p, onTap: () => openPlace(context, p))],
            ),
          ),
      ],
    );
  }

  Widget _typing(ColorScheme cs) => Align(
    alignment: Alignment.centerLeft,
    child: Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(color: cs.surfaceContainerLowest, borderRadius: BorderRadius.circular(18)),
      child: const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
    ),
  );

  Widget _inputBar(ColorScheme cs) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _text,
              textInputAction: TextInputAction.send,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(
                hintText: _listening ? 'Đang nghe…' : 'Hỏi trợ lý…',
                filled: true,
                fillColor: cs.surfaceContainerHighest,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                suffixIcon: IconButton(tooltip: 'Gửi', icon: const Icon(Icons.send_rounded), onPressed: _sending ? null : _send),
              ),
              onSubmitted: (_) => _send(),
            ),
          ),
          const SizedBox(width: 10),
          GlassIconButton(
            icon: _listening ? Icons.stop_rounded : Icons.mic_rounded,
            size: 52,
            tint: _listening ? const Color(0xFFFF3B30) : cs.primary,
            tooltip: _listening ? 'Dừng nghe' : 'Nói',
            onPressed: _sending ? null : _toggleMic,
          ),
        ],
      ),
    ),
  );
}
